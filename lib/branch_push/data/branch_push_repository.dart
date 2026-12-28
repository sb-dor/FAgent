import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';

/// Sends commits to a remote.
abstract interface class IBranchPushRepository {
  /// Pushes [branch] of the repository [root] to the branch of the same name on [remote], and lets
  /// it follow that one when it follows none. Never forced.
  ///
  /// Throws a [BranchMovedException] when the branch is not at [head] any more, the last commit
  /// the user has seen, and a [GitFailedException] with what git or a hook said. [cancelled] stops git.
  Future<void> push(
    String root, {
    required String remote,
    required String branch,
    required String head,
    Future<void>? cancelled,
  });
}

/// [IBranchPushRepository] with `git push`.
final class BranchPushRepositoryImpl implements IBranchPushRepository {
  /// Creates the repository.
  const BranchPushRepositoryImpl({required this._operations});

  final GitOperations _operations;

  @override
  Future<void> push(
    String root, {
    required String remote,
    required String branch,
    required String head,
    Future<void>? cancelled,
  }) async {
    final now = await _operations.run(root, <String>['rev-parse', 'refs/heads/$branch']);
    if (now.trim() != head) throw const BranchMovedException();
    final follows = await _follows(root, branch);
    await _operations.run(
      root,
      // Both names are written out: a branch that follows `origin/main` must not land there, and
      // the settings of the user must not turn this into another push.
      <String>[
        'push',
        '--no-force',
        // Tags are not shown.
        '--no-follow-tags',
        if (!follows) '--set-upstream',
        remote,
        'refs/heads/$branch:refs/heads/$branch',
      ],
      cancelled: cancelled,
    );
  }

  /// Whether [branch] follows a branch of a remote already: that is the choice of the user.
  Future<bool> _follows(String root, String branch) async {
    try {
      await _operations.run(root, <String>['config', '--get', 'branch.$branch.merge']);
      return true;
    } on GitFailedException {
      return false;
    }
  }
}
