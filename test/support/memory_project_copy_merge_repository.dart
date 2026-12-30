import 'dart:async';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/project_copy_merge/data/project_copy_merge_repository.dart';
import 'package:flutter_code_agent/project_copy_merge/models/copy_merge.dart';

/// A copy with [next] to merge.
final class MemoryProjectCopyMergeRepository implements IProjectCopyMergeRepository {
  /// Creates the repository.
  MemoryProjectCopyMergeRepository({
    this.next = const CopyMerge(branch: 'flarness/x', into: 'main', head: 'b', intoHead: 'a'),
  });

  /// What [look] returns.
  CopyMerge next;

  /// Thrown by [look].
  Exception? lookError;

  /// Thrown by the next [merge], once.
  Exception? error;

  /// [merge] waits for it.
  Future<void>? gate;

  /// How often [look] was called.
  int looks = 0;

  /// The copies that were merged, as they were seen.
  final List<(int, CopyMerge)> merges = <(int, CopyMerge)>[];

  @override
  Future<CopyMerge> look(int copyId) async {
    looks++;
    if (lookError case final error?) throw error;
    return next;
  }

  @override
  Future<void> merge(int copyId, CopyMerge seen, {Future<void>? cancelled}) async {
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
    merges.add((copyId, seen));
  }
}
