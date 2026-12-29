import 'dart:io' as io;

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:l/l.dart';
import 'package:path/path.dart' as p;

/// {@template git_worktrees}
/// Makes and removes the worktrees the app keeps in [folder], as `<folder>/<group>/<number>`.
/// Nothing outside [folder] is ever deleted.
/// {@endtemplate}
final class GitWorktrees {
  /// {@macro git_worktrees}
  GitWorktrees({required this._operations, required this.folder});

  final GitOperations _operations;

  /// Where the worktrees are.
  final String folder;

  /// The worktree that [path] is or is in.
  ///
  /// Throws an [ArgumentError] when it is not one of [folder].
  String rootOf(String path) {
    final parts = p.split(p.relative(path, from: folder));
    if (!p.isWithin(folder, path) || parts.length < 2) {
      throw ArgumentError.value(path, 'path', 'is not a copy made by the app');
    }
    return p.join(folder, parts[0], parts[1]);
  }

  /// Checks out [commit] of [repository] at [path], on the new branch [branch].
  ///
  /// Throws a [GitFailedException] with what git or a hook said; [path] and [branch] are then gone.
  Future<void> add(
    String repository,
    String path, {
    required String branch,
    required String commit,
  }) async {
    try {
      io.Directory(p.dirname(path)).createSync(recursive: true);
      await _operations.run(repository, <String>[
        'worktree',
        'add',
        '--no-track',
        '-b',
        branch,
        path,
        commit,
      ]);
    } on Object {
      await remove(repository, path);
      await deleteBranch(repository, branch, at: commit);
      rethrow;
    }
  }

  /// Deletes the worktree at [path] with everything in it. Its branch stays.
  ///
  /// It also runs while the app closes. [repository] may be gone: only the folder is deleted then.
  Future<void> remove(String repository, String path) async {
    final root = rootOf(path);
    final directory = io.Directory(root);
    if (!await _remove(repository, root)) {
      if (directory.existsSync()) await directory.delete(recursive: true);
      // Git forgets a worktree without a folder too. Not `prune`: it would also forget those of the
      // user on a disk that is not there right now.
      await _remove(repository, root);
    }
    final group = directory.parent;
    if (group.existsSync() && group.listSync().isEmpty) group.deleteSync();
  }

  Future<bool> _remove(String repository, String root) async {
    try {
      // Twice: also one the user has locked.
      await _operations.run(repository, <String>[
        'worktree',
        'remove',
        '--force',
        '--force',
        root,
      ], isShort: true);
      return true;
    } on Exception catch (error) {
      l.d('GitWorktrees | git did not remove a worktree: ${error.runtimeType}');
      return false;
    }
  }

  /// Deletes [branch] of [repository] while it is [at] that commit; another one stays. A failure is
  /// only logged.
  Future<void> deleteBranch(String repository, String branch, {required String at}) async {
    try {
      final head = await _operations.run(repository, <String>[
        'rev-parse',
        '-q',
        '--verify',
        'refs/heads/$branch',
      ], isShort: true);
      if (head.trim() != at) return;
      await _operations.run(repository, <String>['branch', '-D', '--', branch], isShort: true);
    } on Exception catch (error) {
      l.d('GitWorktrees | a branch was not deleted: ${error.runtimeType}');
    }
  }
}
