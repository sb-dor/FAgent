import 'dart:io' as io;

import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files_exception.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/project_copy_merge/models/copy_merge.dart';
import 'package:path/path.dart' as p;

/// Brings the commits of a copy into the project it was made of.
abstract interface class IProjectCopyMergeRepository {
  /// What merging the copy [copyId] would do. Changes nothing.
  Future<CopyMerge> look(int copyId);

  /// Merges the copy [copyId] into the branch that is checked out in its project, as the user has
  /// [seen] it.
  ///
  /// Throws a [BranchMovedException] when it is not as [seen] any more or something is in the way,
  /// a `FilesInUseException` while an agent works in the project, an [UnsavedFilesException] while
  /// files of the project or the copy are not saved, and a [GitFailedException] with what git or a
  /// hook said. The project is then as it was. [cancelled] stops git.
  Future<void> merge(int copyId, CopyMerge seen, {Future<void>? cancelled});
}

/// [IProjectCopyMergeRepository] with `git merge`.
final class ProjectCopyMergeRepositoryImpl implements IProjectCopyMergeRepository {
  /// Creates the repository.
  const ProjectCopyMergeRepositoryImpl({
    required this._database,
    required this._hub,
    required this._git,
    required this._operations,
    required this._unsavedFiles,
  });

  final AppDatabase _database;
  final AgentHub _hub;
  final GitCommand _git;
  final GitOperations _operations;
  final IUnsavedFiles _unsavedFiles;

  @override
  Future<CopyMerge> look(int copyId) async {
    final (:copy, :project) = await _rows(copyId);
    return _look(copy.path, await _root(project.path));
  }

  Future<CopyMerge> _look(String copy, String project) async {
    try {
      return await _read(copy, project);
    } on io.ProcessException catch (error) {
      throw GitFailedException(GitOperations.withoutPasswords(error.message));
    }
  }

  Future<CopyMerge> _read(String copy, String project) async {
    final (branch, into, head, intoHead, copyStatus) = await (
      _line(copy, const <String>['symbolic-ref', '-q', '--short', 'HEAD']),
      _line(project, const <String>['symbolic-ref', '-q', '--short', 'HEAD']),
      _git.output(copy, const <String>['rev-parse', '--verify', 'HEAD']),
      _git.output(project, const <String>['rev-parse', '--verify', 'HEAD']),
      _git.status(copy),
    ).wait;
    final (from, to) = (head.trim(), intoHead.trim());
    final range = <String>[from, '--not', to];
    final count = int.parse(
      (await _git.output(project, <String>['rev-list', '--count', ...range])).trim(),
    );
    if (count == 0) {
      return CopyMerge(
        branch: branch,
        into: into,
        head: from,
        intoHead: to,
        uncommitted: copyStatus.length,
      );
    }
    final subjects = await _git.output(project, <String>[
      'log',
      '--no-show-signature',
      '--format=%s',
      '--max-count=${GitChanges.maxSubjects}',
      ...range,
    ]);
    final (:tree, :conflicts) = await _merged(project, from: from, to: to);
    return CopyMerge(
      branch: branch,
      into: into,
      head: from,
      intoHead: to,
      subjects: subjects.trimRight().split('\n'),
      count: count,
      uncommitted: copyStatus.length,
      conflicts: conflicts,
      inTheWay: conflicts.isEmpty
          ? await _inTheWay(project, from: from, to: to, tree: tree)
          : const <String>[],
    );
  }

  /// The tree of the merge, made without touching a file, and the files in conflict.
  Future<({String tree, List<String> conflicts})> _merged(
    String project, {
    required String from,
    required String to,
  }) async {
    final result = await _git.run(project, <String>[
      'merge-tree',
      '--write-tree',
      '--name-only',
      '--no-messages',
      '-z',
      to,
      from,
    ]);
    // 1 is a conflict; an older git does not know the command.
    if (result.exitCode > 1) throw GitFailedException('${result.stderr}'.trim());
    final [tree, ...names] = _names('${result.stdout}');
    return (tree: tree, conflicts: names.toSet().toList());
  }

  /// The files of the project that keep git from the merge, or that it would write over without a
  /// word: one that git ignores.
  Future<List<String>> _inTheWay(
    String project, {
    required String from,
    required String to,
    required String tree,
  }) async {
    final changed = _names(
      await _git.output(project, <String>['diff', '--name-only', '--no-renames', '-z', to, tree]),
    );
    final added = _names(
      await _git.output(project, <String>[
        'diff',
        '--name-only',
        '--no-renames',
        '--diff-filter=A',
        '-z',
        to,
        tree,
      ]),
    ).toSet();
    final status = await _git.status(project, ignored: true);
    // Git puts a merge commit together in the index, so nothing else may be staged. It only moves
    // the branch when the project has no commit of its own.
    final isForward =
        (await _git.run(project, <String>['merge-base', '--is-ancestor', to, from])).exitCode == 0;
    final busy = <String>{
      for (final MapEntry(key: path, value: code) in status.entries)
        if (code != '!!' && (changed.contains(path) || !isForward && !' ?'.contains(code[0]))) path,
      for (final MapEntry(key: path, value: code) in status.entries)
        if (code == '!!')
          // An ignored folder is listed as one entry.
          ...path.endsWith('/')
              ? added.where((file) => file.startsWith(path) && _exists(project, file))
              : <String>[if (added.contains(path)) path],
    };
    return busy.toList()..sort();
  }

  static bool _exists(String root, String file) =>
      io.FileSystemEntity.typeSync(p.join(root, file), followLinks: false) !=
      io.FileSystemEntityType.notFound;

  @override
  Future<void> merge(int copyId, CopyMerge seen, {Future<void>? cancelled}) async {
    final (:copy, :project) = await _rows(copyId);
    final root = await _root(project.path);
    await _hub.whileIdle(root, () {
      if (_unsavedFiles.count(projectId: project.id) > 0 ||
          _unsavedFiles.count(projectId: copy.id) > 0) {
        throw const UnsavedFilesException();
      }
      return _operations.job(() async {
        final now = await _look(copy.path, root);
        if (now != seen || !now.isReady) throw const BranchMovedException();
        await _merge(root, now, cancelled);
      });
    });
  }

  Future<void> _merge(String root, CopyMerge merge, Future<void>? cancelled) async {
    final wasMerging = await _line(root, const <String>['rev-parse', '-q', '--verify', _mergeHead]);
    try {
      await _operations.run(root, <String>[
        'merge',
        // The settings of the user must not turn this into something else.
        '--commit',
        '--no-squash',
        '--no-autostash',
        '--no-edit',
        '-m',
        "Merge branch '${merge.branch}'",
        merge.head,
      ], cancelled: cancelled);
    } on Object {
      // A hook refused the commit, or git was stopped half way.
      if (wasMerging == null &&
          await _line(root, const <String>['rev-parse', '-q', '--verify', _mergeHead]) != null) {
        await _operations.run(root, const <String>['merge', '--abort'], isShort: true);
      }
      rethrow;
    }
  }

  static const String _mergeHead = 'MERGE_HEAD';

  Future<({ProjectRow copy, ProjectRow project})> _rows(int copyId) async {
    Future<ProjectRow> row(int id) =>
        (_database.select(_database.projectsTable)..where((row) => row.id.equals(id))).getSingle();
    final copy = await row(copyId);
    return (copy: copy, project: await row(copy.parentId!));
  }

  Future<String> _root(String folder) async =>
      await _git.root(folder) ?? (throw const GitFailedException(''));

  /// The first line of the output; `null` when git fails.
  Future<String?> _line(String folder, List<String> arguments) async {
    final result = await _git.run(folder, arguments);
    return result.exitCode == 0 ? '${result.stdout}'.trimRight() : null;
  }

  static List<String> _names(String output) => <String>[
    for (final name in output.split('\u0000'))
      if (name.isNotEmpty) name,
  ];
}
