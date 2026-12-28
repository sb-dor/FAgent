import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files_exception.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:l/l.dart';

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
  }) => _hub.whileIdle(root, () async {
    if (_unsavedFiles.count(projectId: projectId) > 0) throw const UnsavedFilesException();
    final untracked = <String>[
      for (final file in files)
        if (file.isUntracked) file.path,
    ];
    // Git commits only files it knows.
    if (untracked.isNotEmpty) {
      await _withPaths(root, const <String>['add', '--intent-to-add'], untracked, cancelled);
    }
    try {
      await _withPaths(
        root,
        <String>['commit', '--only', '--message=$message'],
        <String>[
          for (final file in files) ...<String>[file.path, ?file.from],
        ],
        cancelled,
      );
    } on Object {
      if (untracked.isNotEmpty) await _reset(root, untracked);
      rethrow;
    }
    // A hook that formats adds to the index of this commit only: the one of the user still has the
    // files as they were before.
    final done = await _operations.run(root, const <String>[
      'diff-tree',
      '--root',
      '--no-commit-id',
      '--name-only',
      '-r',
      '-z',
      'HEAD',
    ]);
    await _reset(root, done.split('\u0000')..removeWhere((path) => path.isEmpty));
    return (await _operations.run(root, const <String>['rev-parse', '--short', 'HEAD'])).trim();
  });

  /// Sets [paths] in the index to the last commit; a new file is unknown to git again.
  ///
  /// A failure is not told: the commit is made, or its own failure is what the user has to know.
  Future<void> _reset(String root, List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _withPaths(root, const <String>['reset', '--quiet'], paths, null);
    } on Exception catch (error, stackTrace) {
      l.w('CommitRepository | the index was not updated: ${error.runtimeType}', stackTrace);
    }
  }

  Future<void> _withPaths(
    String root,
    List<String> command,
    List<String> paths,
    Future<void>? cancelled,
  ) => _operations.run(
    root,
    <String>[...command, ..._pathsFromInput],
    variables: _literal,
    input: paths.join('\u0000'),
    cancelled: cancelled,
  );
}
