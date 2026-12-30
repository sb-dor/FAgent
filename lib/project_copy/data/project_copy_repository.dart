import 'dart:io' as io;

import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/flutter_daemon/flutter_executable.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/git/git_worktrees.dart';
import 'package:flutter_code_agent/project_copy/data/branch_words.dart';
import 'package:flutter_code_agent/project_copy/data/copied_files.dart';
import 'package:flutter_code_agent/project_copy/data/unlisted_work.dart';
import 'package:flutter_code_agent/project_copy/models/project_copy_exception.dart';
import 'package:flutter_code_agent/sessions/data/sessions_repository.dart';
import 'package:path/path.dart' as p;

/// A copy that was made. [projectId] is its row; [warning] is what `flutter pub get` said when it
/// failed.
typedef MadeCopy = ({int projectId, String? warning});

/// Gives chats that have not started a copy of their project to work in.
abstract interface class IProjectCopyRepository {
  /// Copies the project of chat [sessionId] at its last commit, on a branch of its own, and moves
  /// the chat there.
  ///
  /// Throws a [NoCopyException] when the project cannot be copied, a [ChatBusyException] when the
  /// chat has started, and a [GitFailedException] with what git or a hook said. The chat is then
  /// where it was and nothing is left of the copy.
  Future<MadeCopy> make(int sessionId);

  /// Moves chat [sessionId] from its copy back to the project, and removes the copy unless another
  /// chat works in it.
  ///
  /// Throws a [CopyHasWorkException] when something was changed in it, and a [ChatBusyException]
  /// when the chat has started. Nothing changes then.
  Future<void> leave(int sessionId);

  /// Names the branch of the copy [projectId] by [message], the first one of its chat. Does nothing
  /// for a branch that has a name, or for a project.
  Future<void> nameBranch(int projectId, String message);
}

/// [IProjectCopyRepository] with `git worktree`.
final class ProjectCopyRepositoryImpl implements IProjectCopyRepository {
  /// Creates the repository.
  ProjectCopyRepositoryImpl({
    required this._database,
    required this._hub,
    required this._git,
    required this._operations,
    required this._worktrees,
    required this._flutter,
    required this._stopApp,
    required this._unsavedFiles,
  });

  final AppDatabase _database;
  final AgentHub _hub;
  final GitCommand _git;
  final GitOperations _operations;
  final GitWorktrees _worktrees;

  /// The `flutter` of the project at a path; `null` when there is none.
  final String? Function(String path) _flutter;

  /// Stops the app that runs from a project.
  final Future<void> Function(int projectId) _stopApp;

  /// How many files of a project are edited and not saved.
  final int Function(int projectId) _unsavedFiles;

  static const String _prefix = 'flarness/';
  static final RegExp _unnamed = RegExp(r'^flarness/chat-\d+$');

  /// Two copies must not take the same number.
  Future<void> _adding = Future<void>.value();

  @override
  Future<MadeCopy> make(int sessionId) => _operations.job(() async {
    final chat = await _chat(sessionId);
    final project = await _project(chat.projectId);
    if (project.parentId != null) return (projectId: project.id, warning: null);

    final root = await _git.root(project.path);
    if (root == null) throw const NoCopyException(NoCopyReason.noGit);
    final inside = (await _git.output(project.path, const <String>[
      'rev-parse',
      '--show-prefix',
    ])).trimRight();
    // The folder of the project must be in the commit too, or the copy would not have it.
    final commit = await _git.run(root, const <String>['rev-parse', '-q', '--verify', 'HEAD']);
    if (commit.exitCode != 0 ||
        (await _git.run(root, <String>['cat-file', '-e', 'HEAD:$inside'])).exitCode != 0) {
      throw const NoCopyException(NoCopyReason.noCommit);
    }

    final head = '${commit.stdout}'.trim();
    final (:folder, :branch) = await _add(root, project, head);
    final path = p.normalize(p.join(folder, inside));
    try {
      await CopiedFiles(git: _git).copy(root, folder, project: inside);
      if (io.File(p.join(folder, '.gitmodules')).existsSync()) {
        await _operations.run(folder, const <String>[
          'submodule',
          'update',
          '--init',
          '--recursive',
        ]);
      }
      final warning = await _pubGet(path);
      return (
        projectId: await _move(chat, project, path: path, branch: branch, commit: head),
        warning: warning,
      );
    } on Object {
      await _worktrees.remove(root, folder);
      await _worktrees.deleteBranch(root, branch, at: head);
      rethrow;
    }
  });

  /// Adds a worktree of [root] under the next number that is free.
  Future<({String folder, String branch})> _add(String root, ProjectRow project, String head) {
    final group = p.join(
      _worktrees.folder,
      '${branchWords(project.name) ?? 'project'}-${project.id}',
    );
    final adding = _adding.then((_) async {
      // A copy whose folder is gone keeps its number while its chat is there.
      final taken = <String>{
        for (final row in await _database.select(_database.projectsTable).get())
          if (row.parentId != null) _worktrees.rootOf(row.path),
      };
      for (var number = 1; ; number++) {
        final folder = p.join(group, '$number');
        final branch = '${_prefix}chat-$number';
        if (taken.contains(folder) ||
            io.FileSystemEntity.typeSync(folder) != io.FileSystemEntityType.notFound ||
            await _hasBranch(root, branch)) {
          continue;
        }
        await _worktrees.add(root, folder, branch: branch, commit: head);
        return (folder: folder, branch: branch);
      }
    });
    _adding = adding.then<void>((_) {}, onError: (Object _) {});
    return adding;
  }

  Future<bool> _hasBranch(String folder, String branch) async =>
      (await _git.run(folder, <String>[
        'show-ref',
        '--verify',
        '--quiet',
        'refs/heads/$branch',
      ])).exitCode ==
      0;

  /// What `flutter pub get` said when it failed in [path]; `null` when it did not.
  Future<String?> _pubGet(String path) async {
    if (!io.File(p.join(path, 'pubspec.yaml')).existsSync()) return null;
    final flutter = _flutter(path);
    if (flutter == null) return flutterNotFoundMessage(path);
    try {
      await _operations.run(path, const <String>['pub', 'get'], executable: flutter);
      return null;
    } on GitFailedException catch (error) {
      return error.output;
    }
  }

  /// Stores the copy of [project] and moves [chat] to it; returns its row.
  Future<int> _move(
    SessionRow chat,
    ProjectRow project, {
    required String path,
    required String branch,
    required String commit,
  }) async {
    final copyId = await _database.transaction(() async {
      final id = await _database
          .into(_database.projectsTable)
          .insert(
            ProjectsTableCompanion.insert(
              path: path,
              name: project.name,
              isFlutter: Value<bool>(project.isFlutter),
              parentId: Value<int?>(project.id),
              branch: Value<String?>(branch),
              baseCommit: Value<String?>(commit),
            ),
          );
      final arguments = await (_database.select(
        _database.runConfigsTable,
      )..where((row) => row.projectId.equals(project.id))).get();
      for (final row in arguments) {
        await _database
            .into(_database.runConfigsTable)
            .insert(row.copyWith(projectId: id).toCompanion(true));
      }
      await _moveRow(chat.id, from: project.id, to: id);
      return id;
    });
    if (await _hub.moveTo(chat.id, path)) return copyId;
    // The first message got in between: its agent works in the project.
    await _database.transaction(() async {
      await (_database.update(_database.sessionsTable)
            ..where((row) => row.projectId.equals(copyId)))
          .write(SessionsTableCompanion(projectId: Value<int>(project.id)));
      await _deleteRow(copyId);
    });
    throw ChatBusyException(chat.id);
  }

  @override
  Future<void> leave(int sessionId) => _operations.job(() async {
    final chat = await _chat(sessionId);
    final copy = await _project(chat.projectId);
    final parentId = copy.parentId;
    if (parentId == null) return;
    final project = await _project(parentId);
    final others = await (_database.select(
      _database.sessionsTable,
    )..where((row) => row.projectId.equals(copy.id) & row.id.equals(sessionId).not())).get();
    if (others.isEmpty) {
      if (await _hasWork(copy, project)) throw const CopyHasWorkException();
      await _stopApp(copy.id);
      // The app takes its time to stop.
      if (await _hasWork(copy, project)) throw const CopyHasWorkException();
    }

    await _moveRow(sessionId, from: copy.id, to: project.id);
    if (!await _hub.moveTo(sessionId, project.path)) {
      await (_database.update(_database.sessionsTable)..where((row) => row.id.equals(sessionId)))
          .write(SessionsTableCompanion(projectId: Value<int>(copy.id)));
      throw ChatBusyException(sessionId);
    }
    if (others.isNotEmpty) return;
    await _worktrees.remove(project.path, copy.path);
    if ((copy.branch, copy.baseCommit) case (final branch?, final commit?)) {
      await _worktrees.deleteBranch(project.path, branch, at: commit);
    }
    await _deleteRow(copy.id);
  });

  /// Whether anything in [copy] would be lost with it.
  Future<bool> _hasWork(ProjectRow copy, ProjectRow project) async {
    if (_unsavedFiles(copy.id) > 0) return true;
    if (!io.Directory(copy.path).existsSync()) return false;
    final root = _worktrees.rootOf(copy.path);
    if ((await _git.status(root, submodules: true)).isNotEmpty) return true;
    final unlisted = UnlistedWork(git: _git);
    final original = await _git.root(project.path);
    if (await unlisted.localFiles(root, original) > 0 ||
        await unlisted.submoduleCommits(root, original) > 0) {
      return true;
    }
    final head = await _git.output(root, const <String>['rev-parse', 'HEAD']);
    return head.trim() != copy.baseCommit;
  }

  @override
  Future<void> nameBranch(int projectId, String message) async {
    final copy = await _project(projectId);
    final branch = copy.branch;
    final words = branchWords(message);
    if (copy.parentId == null || branch == null || words == null || !_unnamed.hasMatch(branch)) {
      return;
    }
    final current = await _git.run(copy.path, const <String>['branch', '--show-current']);
    if ('${current.stdout}'.trim() != branch) return;
    var name = '$_prefix$words';
    for (var number = 2; await _hasBranch(copy.path, name); number++) {
      name = '$_prefix$words-$number';
    }
    await _operations.run(copy.path, <String>['branch', '-m', branch, name]);
    await (_database.update(_database.projectsTable)..where((row) => row.id.equals(projectId)))
        .write(ProjectsTableCompanion(branch: Value<String?>(name)));
  }

  /// The row of a chat that has not started.
  Future<SessionRow> _chat(int sessionId) async {
    final row = await (_database.select(
      _database.sessionsTable,
    )..where((row) => row.id.equals(sessionId))).getSingle();
    if (row.acpSessionId != null || !_hub.canChangeAgent(sessionId)) {
      throw ChatBusyException(sessionId);
    }
    return row;
  }

  Future<ProjectRow> _project(int id) =>
      (_database.select(_database.projectsTable)..where((row) => row.id.equals(id))).getSingle();

  /// Moves the row of chat [sessionId] while it has no agent session.
  Future<void> _moveRow(int sessionId, {required int from, required int to}) async {
    final moved =
        await (_database.update(_database.sessionsTable)..where(
              (row) =>
                  row.id.equals(sessionId) & row.projectId.equals(from) & row.acpSessionId.isNull(),
            ))
            .write(SessionsTableCompanion(projectId: Value<int>(to)));
    if (moved == 0) throw ChatBusyException(sessionId);
  }

  Future<void> _deleteRow(int projectId) =>
      (_database.delete(_database.projectsTable)..where((row) => row.id.equals(projectId))).go();
}
