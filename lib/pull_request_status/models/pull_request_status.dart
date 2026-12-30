import 'package:meta/meta.dart';

/// Where a pull request stands.
enum PullRequestState {
  /// Waits for its merge.
  open,

  /// Its commits are in the base branch.
  merged,

  /// Closed without a merge.
  closed,
}

/// How a check goes, in the order the checks are listed.
enum CheckState {
  /// Failed, or wants something done.
  failed,

  /// Waits or runs.
  running,

  /// Passed.
  passed,

  /// Skipped, cancelled or without a verdict.
  skipped,
}

/// {@template pull_request_check}
/// A check of a pull request.
/// {@endtemplate}
@immutable
final class PullRequestCheck {
  /// {@macro pull_request_check}
  const PullRequestCheck({required this.name, required this.state, this.url, this.jobId});

  /// The name, as the project gave it.
  final String name;

  /// How it goes.
  final CheckState state;

  /// Its page.
  final Uri? url;

  /// The job of GitHub Actions whose log can be read; `null` for a check of another service.
  final String? jobId;

  @override
  bool operator ==(Object other) =>
      other is PullRequestCheck &&
      other.name == name &&
      other.state == state &&
      other.url == url &&
      other.jobId == jobId;

  @override
  int get hashCode => Object.hash(name, state, url, jobId);
}

/// {@template pull_request_status}
/// The pull request of a branch, and its checks.
/// {@endtemplate}
@immutable
final class PullRequestStatus {
  /// {@macro pull_request_status}
  const PullRequestStatus({
    required this.number,
    required this.title,
    required this.url,
    required this.state,
    this.isDraft = false,
    this.base = '',
    this.hasConflicts = false,
    this.checks = const <PullRequestCheck>[],
  });

  /// Its number.
  final int number;

  /// Its title.
  final String title;

  /// Its page.
  final Uri url;

  /// Where it stands.
  final PullRequestState state;

  /// It is not ready for a review.
  final bool isDraft;

  /// The branch it goes into.
  final String base;

  /// It cannot be merged as it is.
  final bool hasConflicts;

  /// The last try of every check, the failed ones first.
  final List<PullRequestCheck> checks;

  /// How many checks are in [state].
  int count(CheckState state) => checks.where((check) => check.state == state).length;

  /// There is something to wait for.
  bool get isRunning =>
      state == PullRequestState.open && checks.any((check) => check.state == CheckState.running);
}
