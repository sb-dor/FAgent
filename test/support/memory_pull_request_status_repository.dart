import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/pull_request_status/data/pull_request_status_repository.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';

/// An [IPullRequestStatusRepository] with what a test gives it.
final class MemoryPullRequestStatusRepository implements IPullRequestStatusRepository {
  /// Creates the repository.
  MemoryPullRequestStatusRepository({this.next, this.log});

  /// What [find] returns.
  PullRequestStatus? next;

  /// What [failedLog] returns.
  String? log;

  /// Thrown by [find] while set.
  Exception? error;

  /// [find] waits for it.
  Future<void>? gate;

  /// [failedLog] waits for it.
  Future<void>? logGate;

  /// The branch of every [find].
  final List<String?> asked = <String?>[];

  @override
  Future<PullRequestStatus?> find(GitChanges changes) async {
    asked.add(changes.branch);
    final answer = next;
    await gate;
    if (error case final Exception error) throw error;
    return answer;
  }

  @override
  Future<String?> failedLog(GitChanges changes, PullRequestCheck check) async {
    await logGate;
    return log;
  }
}
