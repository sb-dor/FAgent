import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:meta/meta.dart';

/// {@template git_changes}
/// What the repository of a project has that its remote, or its last commit, does not.
/// {@endtemplate}
@immutable
final class GitChanges {
  /// {@macro git_changes}
  const GitChanges({
    required this.root,
    required this.files,
    this.head,
    this.branch,
    this.mainBranch,
    this.remote,
    this.isPublished = false,
    this.unpushed = const <String>[],
    this.unpushedCount = 0,
    this.target,
    this.proposedCount = 0,
  });

  /// The root of the repository, with its links resolved.
  final String root;

  /// The files that differ from the last commit.
  final List<GitFile> files;

  /// The hash of the last commit; `null` without one.
  final String? head;

  /// The branch that is checked out; `null` when a commit is ("detached HEAD").
  final String? branch;

  /// The branch pull requests go into, if it is known.
  final String? mainBranch;

  /// Where [branch] is pushed to; `null` when the repository has no remote, or several and no hint
  /// which one.
  final GitRemote? remote;

  /// The remote has a branch of this name, as of the last fetch or push.
  final bool isPublished;

  /// The first lines of the commits a push sends, the newest first; at most [maxSubjects].
  final List<String> unpushed;

  /// How many commits a push sends.
  final int unpushedCount;

  /// Where a pull request goes: `upstream` when there is one, else [remote].
  final GitRemote? target;

  /// How many commits a pull request would have.
  final int proposedCount;

  /// The length of [unpushed].
  static const int maxSubjects = 50;

  /// Work on a branch of its own is not expected here, so a pull request needs a new one.
  bool get isOnMain => branch == null || branch == (mainBranch ?? _usualMain);

  String? get _usualMain => branch == 'main' || branch == 'master' ? branch : null;

  /// There is something to push, and a place for it. A branch whose commits the remote has under
  /// another name can be pushed too.
  bool get canPush =>
      remote != null &&
      branch != null &&
      head != null &&
      (unpushedCount > 0 || (!isPublished && proposedCount > 0));

  /// There is something to propose, on a site whose pages Flarness knows.
  bool get canPropose =>
      remote != null && head != null && target?.forge != null && proposedCount > 0;
}
