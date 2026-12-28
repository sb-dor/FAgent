import 'dart:async';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/turn_files/data/git_snapshots.dart';
import 'package:l/l.dart';

/// {@template snapshot_cleanup}
/// Deletes the snapshots nobody can use: those of a deleted chat, at once, and those older than
/// [keep], when the app starts.
/// {@endtemplate}
final class SnapshotCleanup {
  /// {@macro snapshot_cleanup}
  SnapshotCleanup({required this._database, required this._snapshots, this.keep = defaultKeep});

  final AppDatabase _database;
  final GitSnapshots _snapshots;

  /// [keep] of the app.
  static const Duration defaultKeep = Duration(days: 30);

  /// How long a snapshot is kept.
  final Duration keep;

  StreamSubscription<void>? _deletions;
  Future<void> _last = Future<void>.value();

  /// The clean-up that runs now, for tests.
  Future<void> get settled async {
    // The deletion is announced a moment after it happened.
    await Future<void>.delayed(Duration.zero);
    await _last;
  }

  /// Cleans up and follows the deletions from now on. A failure is only logged.
  Future<void> start() {
    // A removed project deletes its chats, which counts as a deletion here.
    _deletions ??= _database
        .tableUpdates(
          TableUpdateQuery.onTable(_database.sessionsTable, limitUpdateKind: UpdateKind.delete),
        )
        .listen((_) => _run(_forgetDeleted));
    return _run(() async {
      await _forgetDeleted();
      await prune(_snapshots, keep: keep);
    });
  }

  Future<void> _run(Future<void> Function() action) => _last = _last.then((_) async {
    try {
      await action();
    } on Object catch (error, stackTrace) {
      l.w('SnapshotCleanup | $error', stackTrace);
    }
  });

  Future<void> _forgetDeleted() async {
    // The folders first: a chat created in between has its row before it has a folder.
    final folders = _snapshots.chats();
    if (folders.isEmpty) return;
    final sessions = _database.sessionsTable;
    final query = _database.selectOnly(sessions)..addColumns(<Expression<Object>>[sessions.id]);
    final chats = (await query.get()).map((row) => row.read(sessions.id)).toSet();
    final gone = folders.where((id) => !chats.contains(id)).toList();
    if (gone.isEmpty) return;
    await _forget(_snapshots, gone);
  }

  // Both off the UI isolate: there may be thousands of files. Static, so nothing of this object
  // goes along: an isolate does not take a database.

  /// Deletes the snapshots older than [keep], and the oldest of too many.
  static Future<void> prune(GitSnapshots snapshots, {Duration keep = defaultKeep}) =>
      Isolate.run(() => snapshots.prune(olderThan: keep));

  static Future<void> _forget(GitSnapshots snapshots, List<int> chats) =>
      Isolate.run(() => chats.forEach(snapshots.forget));

  /// Stops following the deletions.
  Future<void> dispose() async {
    await _deletions?.cancel();
    await _last;
  }
}
