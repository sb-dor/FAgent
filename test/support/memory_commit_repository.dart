import 'dart:async';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/commit_creation/data/commit_repository.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';

/// An [ICommitRepository] that remembers what it was asked to commit.
final class MemoryCommitRepository implements ICommitRepository {
  /// Thrown by the next [commit], once.
  Exception? error;

  /// [commit] waits for it.
  Future<void>? gate;

  /// Every commit.
  final List<({String root, int projectId, List<String> files, String message})> commits =
      <({String root, int projectId, List<String> files, String message})>[];

  @override
  Future<String> commit(
    String root, {
    required int projectId,
    required List<GitFile> files,
    required String message,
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
    commits.add((
      root: root,
      projectId: projectId,
      files: <String>[for (final file in files) file.path],
      message: message,
    ));
    return 'a1b2c3d';
  }
}
