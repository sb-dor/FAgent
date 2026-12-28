import 'dart:async';

import 'package:flutter_code_agent/turn_restore/data/turn_restore_repository.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_preview.dart';

/// An [ITurnRestoreRepository] with what a test gives it.
final class MemoryTurnRestoreRepository implements ITurnRestoreRepository {
  /// Creates the repository.
  MemoryTurnRestoreRepository({this.next, this.failed = const <String, String>{}});

  /// What [preview] returns; without it there is nothing to restore.
  RestorePreview? next;

  /// What [restore] returns.
  Map<String, String> failed;

  /// Thrown by the next call, once.
  Exception? error;

  /// [restore] waits for it.
  Future<void>? gate;

  /// The `(sessionId, seq)` of every [preview].
  final List<(int, int)> previews = <(int, int)>[];

  /// The files of every [restore].
  final List<Set<String>> restored = <Set<String>>[];

  void _throwError() {
    if (error case final Exception error) {
      this.error = null;
      throw error;
    }
  }

  @override
  Future<RestorePreview> preview(int sessionId, int seq) async {
    previews.add((sessionId, seq));
    _throwError();
    return next ?? RestorePreview(sessionId: sessionId, root: '/p', entries: const []);
  }

  @override
  Future<Map<String, String>> restore(RestorePreview preview, Set<String> paths) async {
    await gate;
    _throwError();
    restored.add(paths);
    return failed;
  }
}
