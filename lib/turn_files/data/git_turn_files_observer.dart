import 'dart:async';
import 'dart:io' as io;
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/turn_files/data/git_command.dart';
import 'package:flutter_code_agent/turn_files/data/git_snapshots.dart';
import 'package:flutter_code_agent/turn_files/data/snapshot_cleanup.dart';
import 'package:flutter_code_agent/turn_files/models/snapshot_file.dart';
import 'package:l/l.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

/// What the observer remembers before a turn.
@immutable
final class TurnFilesSnapshot {
  /// Creates a snapshot.
  const TurnFilesSnapshot({required this.root, required this.status, required this.fingerprints});

  /// Absolute path of the working tree.
  final String root;

  /// Status before the turn.
  final GitStatus status;

  /// Fingerprints of the paths already dirty before the turn.
  final Map<String, String> fingerprints;
}

/// A turn that runs in a work tree.
final class _Turn {
  _Turn(this.root);

  final String root;

  /// Another chat had a turn in the same work tree meanwhile: nobody knows who changed what.
  bool isShared = false;

  late final TurnFilesSnapshot before;

  /// The snapshot of all files before the turn ([GitSnapshots.take]); `null` without one.
  String? tree;

  /// The files git converts, as they were ([SnapshotFile.original]).
  Map<String, String> originals = const <String, String>{};

  /// What a snapshot does not show although it is there: ignored files and folders, and
  /// repositories inside this one.
  Set<String> hidden = const <String>{};
}

/// {@template git_turn_files_observer}
/// Lists the files a turn changed in a git repository — including changes
/// made by shell commands, hooks and formatters, which have no diff event.
///
/// Before the turn it records `git status` and a fingerprint of every path
/// that is already dirty; the turn waits for this. After the turn a path
/// counts as changed when it appeared in or disappeared from the status, its
/// status letters changed, or (still dirty) its fingerprint changed.
///
/// With [GitSnapshots] it also takes a snapshot before and after the turn, so the turn can be
/// taken back, and lists the files the turn committed itself. A snapshot that fails is left out:
/// the turn goes on without it.
/// {@endtemplate}
final class GitTurnFilesObserver implements TurnObserver {
  /// {@macro git_turn_files_observer}
  GitTurnFilesObserver({
    required this._git,
    this._snapshots,
    this.maxSnapshotBytes = 200 * 1024 * 1024,
  });

  final GitCommand _git;
  final GitSnapshots? _snapshots;

  /// A project whose changed and untracked files are larger than this together has no snapshots:
  /// each one would copy them.
  final int maxSnapshotBytes;

  /// Work trees where a snapshot took too long: every later turn would wait for nothing.
  final Set<String> _slow = <String>{};

  final Set<_Turn> _running = <_Turn>{};

  /// What the snapshots since the last [GitSnapshots.prune] may have taken.
  int _taken = 0;

  @override
  Future<Object?> beforeTurn(LiveSession session) async {
    final root = await _git.root(session.cwd);
    if (root == null) return null;
    final turn = _Turn(root);
    for (final other in _running) {
      if (other.root == root) turn.isShared = other.isShared = true;
    }
    _running.add(turn);
    try {
      final status = await _git.status(root, ignored: _snapshots != null && !_slow.contains(root));
      turn.hidden = <String>{
        for (final MapEntry(key: path, value: code) in status.entries)
          if (code == '!!' || path.endsWith('/')) path,
      };
      status.removeWhere((_, code) => code == '!!');
      turn.before = await _fingerprinted(root, status);
      await _takeBefore(session.id, turn);
      return turn;
    } on Object {
      _running.remove(turn);
      rethrow;
    }
  }

  @override
  Future<Map<String, Object?>?> afterTurn(LiveSession session, Object? beforeToken) async {
    if (beforeToken is! _Turn) return null;
    try {
      return await _after(session.id, beforeToken);
    } finally {
      _running.remove(beforeToken);
    }
  }

  Future<Map<String, Object?>?> _after(int sessionId, _Turn turn) async {
    final _Turn(:root, tree: before) = turn;
    final files = await changedSince(turn.before);
    final taken = before == null
        ? null
        : await _guarded(
            root,
            () => _take(sessionId, root, <String>{for (final (path, _) in files) path}),
          );
    final after = taken?.tree;
    final changes = before == null || after == null
        ? null
        : await _guarded(root, () => _snapshots!.changes(sessionId, root, before, after));
    if (changes != null) {
      // Git has no status for what the turn committed.
      // Its status spells a new file as the disk does, its trees like the files beside it.
      final listed = <String>{for (final (path, _) in files) path};
      final onlyListed = <String>{
        for (final path in listed)
          if (!changes.containsKey(path)) path.toLowerCase(),
      };
      files
        ..addAll(<(String, String)>[
          for (final MapEntry(key: path, value: (:before, :after)) in changes.entries)
            if (!listed.contains(path) && !onlyListed.contains(path.toLowerCase()))
              (
                path,
                before == null
                    ? 'A '
                    : after == null
                    ? 'D '
                    : 'M ',
              ),
        ])
        ..sort((a, b) => a.$1.compareTo(b.$1));
    }
    await _prune();
    if (files.isEmpty) return null;
    return <String, Object?>{
      'root': root,
      'files': <Object?>[
        for (final (path, status) in files) <String, Object?>{'path': path, 'status': status},
      ],
      if (changes != null) ...<String, Object?>{
        'before': before,
        'after': after,
        if (turn.isShared) 'shared': true,
        // New to git, but not new: taking the turn back must not delete them.
        if (<String>[
              for (final MapEntry(key: path, value: change) in changes.entries)
                if (change.before == null && GitSnapshots.isIn(path, turn.hidden)) path,
            ]
            case final existed when existed.isNotEmpty)
          'existed': existed,
        if (<String, Object?>{
              for (final MapEntry(key: path, value: change) in changes.entries)
                if (change.before != null) path: ?turn.originals[path],
            }
            case final originals when originals.isNotEmpty)
          'originals': originals,
        if (<String, Object?>{
              for (final MapEntry(key: path, value: change) in changes.entries)
                if (change.after != null) path: ?taken?.originals[path],
            }
            case final originals when originals.isNotEmpty)
          'originals_after': originals,
      },
    };
  }

  Future<void> _takeBefore(int sessionId, _Turn turn) async {
    final root = turn.root;
    if (_snapshots == null || _slow.contains(root)) return;
    final taken = await _guarded(
      root,
      () => _take(sessionId, root, turn.before.status.keys.toSet(), andFiltered: true),
    );
    if (taken == null) return;
    turn
      ..tree = taken.tree
      ..originals = taken.originals;
  }

  /// A snapshot of [root], where [dirty] is changed, with the originals of the files git converts;
  /// `null` when it would be too large.
  Future<({String tree, Map<String, String> originals})?> _take(
    int sessionId,
    String root,
    Set<String> dirty, {
    bool andFiltered = false,
  }) async {
    final snapshots = _snapshots!;
    final converted = await snapshots.converted(root, dirty, andFiltered: andFiltered);
    if (!await _fits(root, <String>{...dirty, ...converted})) return null;
    final originals = await snapshots.keepOriginals(sessionId, root, converted);
    return (tree: await snapshots.take(sessionId, root), originals: originals);
  }

  /// Whether [paths], which a snapshot would copy, are not too large.
  Future<bool> _fits(String root, Set<String> paths) async {
    final bytes = await _bytesOf(root, paths.toList());
    if (bytes > maxSnapshotBytes) return false;
    _taken += bytes;
    return true;
  }

  // Static, as everything an isolate gets: nothing of the observer goes along.
  static Future<int> _bytesOf(String root, List<String> paths) =>
      Isolate.run(() => _bytes(root, paths));

  /// Deletes the oldest snapshots once new ones may have taken a good part of what all may.
  Future<void> _prune() async {
    final snapshots = _snapshots;
    if (snapshots == null || _taken < snapshots.maxBytes ~/ 4) return;
    _taken = 0;
    try {
      await SnapshotCleanup.prune(snapshots);
    } on Object catch (error, stackTrace) {
      l.w('GitTurnFilesObserver | could not delete old snapshots: $error', stackTrace);
    }
  }

  /// The result of [action], or `null` when it fails or takes too long as a whole: a turn goes on
  /// without its snapshot.
  Future<T?> _guarded<T>(String root, Future<T?> Function() action) async {
    try {
      return await action().timeout(_snapshots!.timeout);
    } on TimeoutException catch (error) {
      _slow.add(root);
      l.w('GitTurnFilesObserver | no more snapshots in this run, they take too long: $error');
      return null;
    } on Object catch (error, stackTrace) {
      l.w('GitTurnFilesObserver | no snapshot: $error', stackTrace);
      return null;
    }
  }

  static int _bytes(String root, List<String> paths) {
    var bytes = 0;
    for (final path in paths) {
      final stat = io.FileStat.statSync(p.join(root, path));
      if (stat.type == io.FileSystemEntityType.file) bytes += stat.size;
    }
    return bytes;
  }

  /// Snapshot of [folder], or `null` when it is not inside a git work tree.
  Future<TurnFilesSnapshot?> snapshot(String folder) async {
    final root = await _git.root(folder);
    return root == null ? null : _fingerprinted(root, await _git.status(root));
  }

  static Future<TurnFilesSnapshot> _fingerprinted(String root, GitStatus status) async {
    final fingerprints = await Isolate.run(() => fingerprintAll(root, status.keys.toList()));
    return TurnFilesSnapshot(root: root, status: status, fingerprints: fingerprints);
  }

  /// Paths (relative to the work tree) changed since [before], with their
  /// status letters now (`clean` when the path is no longer dirty).
  Future<List<(String, String)>> changedSince(TurnFilesSnapshot before) async {
    final after = await _git.status(before.root);
    final both = <String>[
      for (final path in after.keys)
        if (before.status[path] == after[path]) path,
    ];
    final fingerprints = await Isolate.run(() => fingerprintAll(before.root, both));
    final changed = <(String, String)>[
      for (final MapEntry(key: path, value: status) in after.entries)
        if (before.status[path] != status || before.fingerprints[path] != fingerprints[path])
          (path, status),
      for (final path in before.status.keys)
        if (!after.containsKey(path)) (path, 'clean'),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return changed;
  }

  /// Fingerprints [paths] under [root] without following links: regular
  /// files by SHA-256 of their content, links by their target text, anything
  /// else (directory, FIFO, device, missing) by a type marker — never opened.
  @visibleForTesting
  static Map<String, String> fingerprintAll(String root, List<String> paths) => <String, String>{
    for (final path in paths) path: _fingerprint(p.join(root, path)),
  };

  static String _fingerprint(String path) {
    try {
      return switch (io.FileSystemEntity.typeSync(path, followLinks: false)) {
        io.FileSystemEntityType.file => 'file:${sha256.convert(io.File(path).readAsBytesSync())}',
        io.FileSystemEntityType.link => 'link:${io.Link(path).targetSync()}',
        io.FileSystemEntityType.directory => 'dir',
        io.FileSystemEntityType.notFound => 'missing',
        _ => 'special',
      };
    } on io.FileSystemException catch (error) {
      return 'unreadable:${error.osError?.errorCode}';
    }
  }
}
