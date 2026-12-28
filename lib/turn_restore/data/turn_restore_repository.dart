import 'dart:io' as io;

import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files_exception.dart';
import 'package:flutter_code_agent/turn_files/data/git_snapshots.dart';
import 'package:flutter_code_agent/turn_files/models/snapshot_file.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_preview.dart';
import 'package:flutter_code_agent/turn_restore/models/turn_restore_exceptions.dart';
import 'package:l/l.dart';

/// Takes back what a chat did to the files of its project.
///
/// Both methods throw [FilesInUseException] while an agent works in the project and
/// [UnsavedFilesException] while files of the project are not saved.
abstract interface class ITurnRestoreRepository {
  /// What it takes to bring the files back to before event [seq] of chat [sessionId]: the files of
  /// a turn, or an earlier restore, which is how a restore is undone.
  ///
  /// Throws [SnapshotsGoneException] when they are no longer kept.
  Future<RestorePreview> preview(int sessionId, int seq);

  /// Brings the files [paths] of [preview] back, tells the journal, and returns the files that
  /// could not be, with the reason.
  ///
  /// Throws [FilesChangedException], and touches nothing, when one of them is no longer what
  /// [preview] says.
  Future<Map<String, String>> restore(RestorePreview preview, Set<String> paths);
}

/// [ITurnRestoreRepository] with the snapshots the turns left.
final class TurnRestoreRepositoryImpl implements ITurnRestoreRepository {
  /// Creates the repository.
  TurnRestoreRepositoryImpl({
    required this._database,
    required this._hub,
    required this._git,
    required this._snapshots,
    required this._unsavedFiles,
  });

  final AppDatabase _database;
  final AgentHub _hub;
  final GitCommand _git;
  final GitSnapshots _snapshots;
  final IUnsavedFiles _unsavedFiles;

  @override
  Future<RestorePreview> preview(int sessionId, int seq) async {
    final live = await _hub.session(sessionId);
    final events = <SessionEvent>[
      for (final event in live.store.eventsView)
        if (event.seq >= seq &&
            (event.kind == SessionEventKind.turnFiles ||
                event.kind == SessionEventKind.restoredFiles))
          event,
    ];
    final root = events.firstOrNull?.payload['root'];
    if (root is! String) throw const SnapshotsGoneException();
    return _whileFree(sessionId, root, () async {
      final steps = <Map<String, SnapshotChange>>[];
      final shared = <String>{};
      var unknown = 0;
      for (final event in events) {
        // The folder may have become a work tree of its own, with other paths.
        final step = event.payload['root'] == root ? await _step(sessionId, root, event) : null;
        if (step != null) {
          steps.add(step);
          if (event.payload['shared'] == true) shared.addAll(step.keys);
        } else if (event.seq == seq) {
          throw const SnapshotsGoneException();
        } else {
          unknown++;
        }
      }
      final paths = <String>{for (final step in steps) ...step.keys};
      final now = await _current(sessionId, root, paths);
      final entries = planRestore(steps: steps, now: now, shared: shared);
      final missing = await _snapshots.missing(sessionId, root, <SnapshotFile>[
        for (final entry in entries) ?entry.target,
      ]);
      return RestorePreview(
        sessionId: sessionId,
        root: root,
        entries: missing.isEmpty
            ? entries
            : planRestore(steps: steps, now: now, missing: missing, shared: shared),
        isLast: events.length == 1,
        unknownTurns: unknown,
      );
    });
  }

  /// What [event] did to the files; `null` when nobody knows any more.
  Future<Map<String, SnapshotChange>?> _step(int sessionId, String root, SessionEvent event) async {
    if (isCopiedEvent(event)) return null;
    final payload = event.payload;
    if (event.kind == SessionEventKind.restoredFiles) {
      final files = payload['files'];
      return <String, SnapshotChange>{
        if (files is List<Object?>)
          for (final file in files)
            if (file case {'path': final String path})
              path: (
                before: SnapshotFile.parse(file['before']),
                after: SnapshotFile.parse(file['after']),
              ),
      };
    }
    if (payload case {'before': final String before, 'after': final String after}) {
      try {
        final changes = await _snapshots.changes(sessionId, root, before, after);
        final existed = switch (payload['existed']) {
          final List<Object?> paths => paths.toSet(),
          _ => const <Object?>{},
        };
        final originals = _originals(payload['originals']);
        final originalsAfter = _originals(payload['originals_after']);
        return <String, SnapshotChange>{
          for (final MapEntry(key: path, value: change) in changes.entries)
            if (!existed.contains(path))
              path: (
                before: change.before?.withOriginal(originals[path]),
                after: change.after?.withOriginal(originalsAfter[path]),
              ),
        };
      } on io.ProcessException {
        return null;
      }
    }
    return null;
  }

  static Map<String, String> _originals(Object? json) => <String, String>{
    if (json is Map<Object?, Object?>)
      for (final MapEntry(:key, :value) in json.entries)
        if (key is String && value is String) key: value,
  };

  @override
  Future<Map<String, String>> restore(RestorePreview preview, Set<String> paths) async {
    final RestorePreview(:sessionId, :root) = preview;
    final live = await _hub.session(sessionId);
    return _whileFree(sessionId, root, () async {
      final entries = <RestoreEntry>[
        for (final entry in preview.entries)
          if (entry.isKept && paths.contains(entry.path)) entry,
      ];
      final selected = <String>{for (final entry in entries) entry.path};
      var now = const <String, SnapshotFile>{};
      final failed = await _snapshots.write(
        sessionId,
        root,
        target: <String, SnapshotFile?>{for (final entry in entries) entry.path: entry.target},
        now: <String, SnapshotFile?>{for (final entry in entries) entry.path: entry.now},
        beforeChange: () async {
          // The last look: an edit made since the preview stops the restore.
          now = await _current(sessionId, root, selected);
          final changed = <String>[
            for (final entry in entries)
              if (SnapshotFile.differ(now[entry.path], entry.now)) entry.path,
          ];
          if (changed.isNotEmpty) throw FilesChangedException(changed);
        },
      );
      final restored = entries.where((entry) => !failed.containsKey(entry.path)).toList();
      if (restored.isEmpty) return failed;
      final status = await _statusOf(root);
      await live.store.addDurable(
        SessionEventOrigin.app,
        SessionEventKind.restoredFiles,
        <String, Object?>{
          'root': root,
          'files': <Object?>[
            for (final entry in restored)
              <String, Object?>{
                'path': entry.path,
                'status': status == null ? '' : status[entry.path] ?? 'clean',
                'before': now[entry.path]?.toString(),
                'after': entry.target?.toString(),
              },
          ],
          if (failed.isNotEmpty)
            'failed': <Object?>[
              for (final MapEntry(key: path, value: reason) in failed.entries)
                <String, Object?>{'path': path, 'reason': reason},
            ],
        },
      );
      return failed;
    });
  }

  /// What is at [paths] now. It is kept, so an undo can bring it back.
  Future<Map<String, SnapshotFile>> _current(int sessionId, String root, Set<String> paths) async {
    final originals = await _snapshots.keepOriginals(
      sessionId,
      root,
      await _snapshots.converted(root, paths),
    );
    final files = await _snapshots.current(sessionId, root, paths);
    return files.map((path, file) => MapEntry(path, file.withOriginal(originals[path])));
  }

  /// The status of [root], or `null` when git fails: the files are back then, and the journal must
  /// say so.
  Future<GitStatus?> _statusOf(String root) async {
    try {
      return await _git.status(root, timeout: _snapshots.timeout);
    } on Exception catch (error, stackTrace) {
      l.w('TurnRestoreRepository | no status after a restore: $error', stackTrace);
      return null;
    }
  }

  /// Runs [action] while no agent works in [root] and all files of the chat's project are saved.
  Future<T> _whileFree<T>(int sessionId, String root, Future<T> Function() action) async {
    final sessions = _database.sessionsTable;
    final chat = await (_database.select(
      sessions,
    )..where((s) => s.id.equals(sessionId))).getSingle();
    return _hub.whileIdle(root, () {
      if (_unsavedFiles.count(projectId: chat.projectId) > 0) throw const UnsavedFilesException();
      return action();
    });
  }
}
