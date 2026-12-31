import 'dart:io' as io;

import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/chat_queue/queued_chats.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/git/git_worktrees.dart';
import 'package:flutter_code_agent/project_copy/data/unlisted_work.dart';
import 'package:flutter_code_agent/project_copy_deletion/models/copy_contents.dart';
import 'package:flutter_code_agent/shell_command/models/command_running_exception.dart';

/// Deletes copies of projects with the chats in them.
abstract interface class IProjectCopyDeletionRepository {
  /// What is in the copy [projectId], or in every copy of the project [projectId], by the id of the
  /// copy. Changes nothing.
  Future<Map<int, CopyContents>> look(int projectId);

  /// Deletes the copy [projectId], or every copy of the project [projectId], as the user has [seen]
  /// them. Commits that are nowhere else stay on a branch. The project itself is left alone.
  ///
  /// Throws a [CopyChangedException] when they are not as [seen] any more, and a
  /// [CommandRunningException] while a command of the user runs in one of them,
  /// [FilesInUseException] while an agent works in one of them or in the project they are of:
  /// nothing is deleted then. A copy that changes while others are being deleted stays, with those
  /// after it.
  Future<void> delete(int projectId, Map<int, CopyContents> seen);
}

/// [IProjectCopyDeletionRepository] with `git worktree`.
final class ProjectCopyDeletionRepositoryImpl implements IProjectCopyDeletionRepository {
  /// Creates the repository.
  const ProjectCopyDeletionRepositoryImpl({
    required this._database,
    required this._hub,
    required this._git,
    required this._operations,
    required this._worktrees,
    required this._stopApp,
    required this._queuedChats,
    required this._runningCommands,
  });

  final AppDatabase _database;
  final AgentHub _hub;
  final GitCommand _git;
  final GitOperations _operations;
  final GitWorktrees _worktrees;

  /// Stops the app that runs from a project.
  final Future<void> Function(int projectId) _stopApp;
  final IQueuedChats _queuedChats;

  /// The chats with a command of the user that still runs, in the folder of their project.
  final Set<int> Function() _runningCommands;

  @override
  Future<Map<int, CopyContents>> look(int projectId) async {
    final rows = await _rows(projectId);
    return <int, CopyContents>{
      for (final copy in rows.copies) copy.id: await _look(copy, rows.project),
    };
  }

  Future<CopyContents> _look(ProjectRow copy, ProjectRow project) async {
    final root = _worktrees.rootOf(copy.path);
    final chats = (await _chats(copy.id)).length;
    if (!io.Directory(root).existsSync()) {
      final branch = copy.branch;
      final head = branch == null ? null : await _commit(project.path, 'refs/heads/$branch');
      return CopyContents(
        branch: branch,
        head: head,
        ownCommits: head == null ? 0 : await _own(project.path, head, branch),
        chats: chats,
        isGone: true,
      );
    }
    final GitStatus status;
    try {
      status = await _git.status(root, submodules: true);
    } on io.ProcessException {
      return CopyContents(branch: copy.branch, chats: chats, isUnreadable: true);
    }
    final branch = await _line(root, const <String>['symbolic-ref', '-q', '--short', 'HEAD']);
    final head = await _commit(root, 'HEAD');
    final unlisted = UnlistedWork(git: _git);
    final original = await _git.root(project.path);
    return CopyContents(
      branch: branch,
      head: head,
      uncommitted: status.length,
      localFiles: await unlisted.localFiles(root, original),
      submoduleCommits: await unlisted.submoduleCommits(root, original),
      ownCommits: head == null ? 0 : await _own(root, head, branch),
      chats: chats,
    );
  }

  /// How many commits up to [head] only [branch] has.
  Future<int> _own(String folder, String head, String? branch) async => int.parse(
    (await _git.output(folder, <String>[
      'rev-list',
      '--count',
      head,
      '--not',
      if (branch != null) '--exclude=$branch',
      '--branches',
      '--remotes',
      '--tags',
    ])).trim(),
  );

  @override
  Future<void> delete(int projectId, Map<int, CopyContents> seen) async {
    final (:copies, :project) = await _rows(projectId);
    if (projectId == project.id && await _isBusy(project.id)) throw const FilesInUseException();
    // All of them first: deleting one and then stopping would be a surprise.
    for (final copy in copies) {
      if (await _isBusy(copy.id)) throw const FilesInUseException();
      final running = _runningCommands();
      if ((await _chats(copy.id)).any((chat) => running.contains(chat.id))) {
        throw const CommandRunningException();
      }
    }
    if (!const MapEquality<int, CopyContents>().equals(await look(projectId), seen)) {
      throw const CopyChangedException();
    }
    for (final copy in copies) {
      await _hub.whileIdle(
        _worktrees.rootOf(copy.path),
        () => _operations.job(() => _delete(copy, project, seen[copy.id]!)),
      );
    }
  }

  Future<void> _delete(ProjectRow copy, ProjectRow project, CopyContents seen) async {
    // The app takes its time to stop, so the look comes after it.
    await _stopApp(copy.id);
    if (await _look(copy, project) != seen) throw const CopyChangedException();
    final CopyContents(:branch, :head, :ownCommits) = seen;
    if (branch == null && head != null && ownCommits > 0) {
      await _operations.run(project.path, <String>[
        'branch',
        '--no-track',
        await _freeName(project.path, copy.branch ?? 'flarness/chat'),
        head,
      ], isShort: true);
    }
    await _worktrees.remove(project.path, copy.path);
    if (copy.branch case final own?) {
      // Only the branch the app has made, and only while nothing is lost with it.
      if (branch == own && head != null && ownCommits == 0) {
        await _worktrees.deleteBranch(project.path, own, at: head);
      } else if (branch != own && copy.baseCommit != null) {
        await _worktrees.deleteBranch(project.path, own, at: copy.baseCommit!);
      }
    }
    final chats = await _chats(copy.id);
    // The foreign keys cascade: the chats and their events go with the copy.
    await (_database.delete(_database.projectsTable)..where((row) => row.id.equals(copy.id))).go();
    for (final chat in chats) {
      _queuedChats.discard(chat.id);
    }
  }

  Future<String> _freeName(String folder, String wanted) async {
    var name = wanted;
    for (var number = 2; await _commit(folder, 'refs/heads/$name') != null; number++) {
      name = '$wanted-$number';
    }
    return name;
  }

  Future<bool> _isBusy(int projectId) async =>
      (await _chats(projectId)).any((chat) => _hub.opened(chat.id)?.status.value.isBusy ?? false);

  Future<List<SessionRow>> _chats(int projectId) => (_database.select(
    _database.sessionsTable,
  )..where((row) => row.projectId.equals(projectId))).get();

  Future<({List<ProjectRow> copies, ProjectRow project})> _rows(int projectId) async {
    final projects = _database.projectsTable;
    Future<ProjectRow> row(int id) =>
        (_database.select(projects)..where((row) => row.id.equals(id))).getSingle();
    final chosen = await row(projectId);
    if (chosen.parentId case final parentId?) {
      return (copies: <ProjectRow>[chosen], project: await row(parentId));
    }
    final copies =
        await (_database.select(projects)
              ..where((row) => row.parentId.equals(projectId))
              ..orderBy(<OrderClauseGenerator<$ProjectsTableTable>>[
                (row) => OrderingTerm.asc(row.id),
              ]))
            .get();
    return (copies: copies, project: chosen);
  }

  Future<String?> _commit(String folder, String name) =>
      _line(folder, <String>['rev-parse', '-q', '--verify', '$name^{commit}']);

  /// The first line of the output; `null` when git fails.
  Future<String?> _line(String folder, List<String> arguments) async {
    final result = await _git.run(folder, arguments);
    return result.exitCode == 0 ? '${result.stdout}'.trimRight() : null;
  }
}
