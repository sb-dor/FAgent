import 'dart:async';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/branch_push/data/branch_push_repository.dart';

/// An [IBranchPushRepository] that remembers what it was asked to push.
final class MemoryBranchPushRepository implements IBranchPushRepository {
  /// Thrown by the next [push], once.
  Exception? error;

  /// [push] waits for it.
  Future<void>? gate;

  /// `root remote branch` of every push.
  final List<String> pushes = <String>[];

  @override
  Future<void> push(
    String root, {
    required String remote,
    required String branch,
    required String head,
    Future<void>? cancelled,
  }) async {
    if (gate case final gate?) {
      await Future.any(<Future<void>>[
        gate,
        ?cancelled?.then((_) => throw const GitCancelledException()),
      ]);
    }
    if (error case final Exception error) {
      this.error = null;
      throw error;
    }
    pushes.add('$root $remote $branch');
  }
}
