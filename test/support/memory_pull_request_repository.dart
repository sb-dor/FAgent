import 'dart:async';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/pull_request/data/pull_request_repository.dart';
import 'package:flutter_code_agent/pull_request/models/pull_request_draft.dart';

/// An [IPullRequestRepository] that remembers what it was asked to create.
final class MemoryPullRequestRepository implements IPullRequestRepository {
  /// What [prepare] returns.
  PullRequestDraft draft = const PullRequestDraft(
    title: 'feat: a thing',
    body: 'Because.',
    subjects: <String>['feat: a thing'],
    hasCli: true,
  );

  /// Thrown by the next [open], once.
  Exception? error;

  /// Thrown by [prepare].
  Exception? prepareError;

  /// [open] waits for it.
  Future<void>? gate;

  /// Every [open] that went through or failed.
  final List<({String base, String title, String body, bool withCli, String? newBranch})> opened =
      <({String base, String title, String body, bool withCli, String? newBranch})>[];

  @override
  Future<PullRequestDraft> prepare(GitChanges changes) async {
    if (prepareError case final Exception error) throw error;
    return draft;
  }

  @override
  Future<Uri> open(
    GitChanges changes, {
    required String base,
    required String title,
    required String body,
    required bool withCli,
    String? newBranch,
    Future<void>? cancelled,
  }) async {
    if (gate case final gate?) {
      await Future.any(<Future<void>>[
        gate,
        ?cancelled?.then((_) => throw const GitCancelledException()),
      ]);
    }
    opened.add((base: base, title: title, body: body, withCli: withCli, newBranch: newBranch));
    if (error case final Exception error) {
      this.error = null;
      throw error;
    }
    return Uri.parse(withCli ? 'https://github.com/a/b/pull/1' : 'https://github.com/a/b/compare');
  }
}
