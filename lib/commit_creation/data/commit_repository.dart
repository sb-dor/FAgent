import 'dart:io' as io;

import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files_exception.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/turn_files/models/file_change_kind.dart';
import 'package:l/l.dart';
import 'package:path/path.dart' as p;

/// Commits files of a repository.
abstract interface class ICommitRepository {
  /// Commits [files], as they are on the disk, and returns the short hash of the commit. What is
  /// staged for other files stays staged.
  ///
  /// Throws [FilesInUseException] while an agent works in [root], [UnsavedFilesException] while
  /// files of project [projectId] are not saved, and a `GitFailedException` with what git or a hook
  /// said. The index is then as it was. [cancelled] stops git and its hooks.
  Future<String> commit(
    String root, {
    required int projectId,
    required List<GitFile> files,
    required String message,
    Future<void>? cancelled,
  });
}

/// [ICommitRepository] with `git commit`.
final class CommitRepositoryImpl implements ICommitRepository {
  /// Creates the repository.
  const CommitRepositoryImpl({
    required this._operations,
    required this._hub,
    required this._unsavedFiles,
  });

  final GitOperations _operations;
  final AgentHub _hub;
  final IUnsavedFiles _unsavedFiles;

  /// Paths go to the standard input: there may be too many for a command line, and a name like
  /// `[id].dart` is a name and not a pattern.
  static const List<String> _pathsFromInput = <String>[
    '--pathspec-from-file=-',
    '--pathspec-file-nul',
  ];
  static const Map<String, String> _literal = <String, String>{'GIT_LITERAL_PATHSPECS': '1'};

  @override
  Future<String> commit(
    String root, {
    required int projectId,
    required List<GitFile> files,
    required String message,
    Future<void>? cancelled,
  }) => _hub.whileIdle(root, () {
    if (_unsavedFiles.count(projectId: projectId) > 0) throw const UnsavedFilesException();
    return _operations.job(() => _commit(root, files, message, cancelled));
  });

  /// The commit is put together in an index of its own, like git does for `commit --only`, and the
  /// one of the user is not touched until it is made. Unlike there, a file that was taken out of
  /// git and is still on the disk (`git rm --cached .env`) is deleted in the commit, as it is
  /// shown, and its content does not get in.
  Future<String> _commit(
    String root,
    List<GitFile> files,
    String message,
    Future<void>? cancelled,
  ) async {
    final before = await _revision(root, 'HEAD');
    final command = <String>['commit', '--message=$message'];
    for (final other in const <String>['MERGE_HEAD', 'CHERRY_PICK_HEAD']) {
      if (await _revision(root, other) == null) continue;
      // Git refuses to commit a part of the files now, and says why.
      await _withPaths(
        root,
        <String>[...command, '--only'],
        <String>[for (final file in files) file.path],
        cancelled: cancelled,
      );
    }

    final folder = (await _operations.run(root, const <String>[
      'rev-parse',
      '--absolute-git-dir',
    ])).trim();
    final index = p.join(folder, 'flarness-index-${io.pid}');
    final variables = <String, String>{'GIT_INDEX_FILE': index};
    try {
      // Starting from the index of the user, git does not have to read every file again.
      final own = io.File(p.join(folder, 'index'));
      if (own.existsSync()) await own.copy(index);
      await _operations.run(root, <String>[
        'read-tree',
        if (before == null) '--empty' else ...<String>['--reset', 'HEAD'],
      ], variables: variables);
      final (:present, :deleted) = _split(root, files);
      if (deleted.isNotEmpty) {
        await _operations.run(
          root,
          const <String>['update-index', '--force-remove', '-z', '--stdin'],
          variables: variables,
          input: deleted.join('\u0000'),
        );
      }
      if (present.isNotEmpty) {
        // Forced: a file git knows may be ignored.
        await _withPaths(
          root,
          const <String>['add', '--force'],
          present,
          variables: variables,
          cancelled: cancelled,
        );
      }
      await _operations.run(root, command, variables: variables, cancelled: cancelled);
    } on GitCancelledException {
      // Only a hook that runs after the commit may have been stopped.
      if (await _revision(root, 'HEAD') == before) rethrow;
    } finally {
      for (final file in <io.File>[io.File(index), io.File('$index.lock')]) {
        if (file.existsSync()) file.deleteSync();
      }
    }

    final done = await _short(root, const <String>[
      'diff-tree',
      '--root',
      '--no-commit-id',
      '--name-only',
      '-r',
      '-z',
      'HEAD',
    ]);
    await _reset(root, done.split('\u0000')..removeWhere((path) => path.isEmpty));
    return (await _short(root, const <String>['rev-parse', '--short', 'HEAD'])).trim();
  }

  /// What the commit takes from the disk, and what it deletes.
  static ({List<String> present, List<String> deleted}) _split(String root, List<GitFile> files) {
    final present = <String>{};
    final deleted = <String>{};
    for (final file in files) {
      if (file.from case final from?) deleted.add(from);
      final isThere =
          io.FileSystemEntity.typeSync(p.join(root, file.path), followLinks: false) !=
          io.FileSystemEntityType.notFound;
      (isThere && file.kind != FileChangeKind.deleted ? present : deleted).add(file.path);
    }
    return (present: present.toList(), deleted: deleted.difference(present).toList());
  }

  /// The hash of [name]; `null` when there is none.
  Future<String?> _revision(String root, String name) async {
    try {
      return await _short(root, <String>['rev-parse', '-q', '--verify', name]);
    } on GitFailedException {
      return null;
    }
  }

  /// A command that also runs while the app closes, to leave the repository in order.
  Future<String> _short(String root, List<String> command) =>
      _operations.run(root, command, isShort: true);

  /// Sets [paths] in the index of the user to the last commit.
  ///
  /// A failure is not told: the commit is made.
  Future<void> _reset(String root, List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _withPaths(root, const <String>['reset', '--quiet'], paths, isShort: true);
    } on Exception catch (error, stackTrace) {
      l.w('CommitRepository | the index was not updated: ${error.runtimeType}', stackTrace);
    }
  }

  Future<void> _withPaths(
    String root,
    List<String> command,
    List<String> paths, {
    Map<String, String> variables = const <String, String>{},
    Future<void>? cancelled,
    bool isShort = false,
  }) => _operations.run(
    root,
    <String>[...command, ..._pathsFromInput],
    variables: <String, String>{..._literal, ...variables},
    input: paths.join('\u0000'),
    cancelled: cancelled,
    isShort: isShort,
  );
}
