import 'package:flutter_code_agent/turn_files/models/snapshot_file.dart';
import 'package:meta/meta.dart';

/// What a restore does with a file.
enum RestoreKind {
  /// Its earlier content comes back.
  revert,

  /// It is there again: the chat had deleted it.
  recreate,

  /// It goes: the chat had created it.
  delete,
}

/// {@template restore_entry}
/// One file a restore can take back.
/// {@endtemplate}
@immutable
final class RestoreEntry {
  /// {@macro restore_entry}
  const RestoreEntry({
    required this.path,
    required this.target,
    required this.now,
    this.changedSince = false,
    this.isKept = true,
  });

  /// Path relative to the root of the work tree.
  final String path;

  /// What the file becomes; `null` when it was not there.
  final SnapshotFile? target;

  /// What the file is now; `null` when it is not there.
  final SnapshotFile? now;

  /// Somebody else than the chat changed the file since [target], or may have.
  final bool changedSince;

  /// The content of [target] is still there.
  final bool isKept;

  /// What the restore does with the file.
  RestoreKind get kind => target == null
      ? RestoreKind.delete
      : now == null
      ? RestoreKind.recreate
      : RestoreKind.revert;

  /// Whether the file is selected at first: nobody else's edits are lost by it.
  bool get selected => isKept && !changedSince;
}

/// Follows every file through [steps], the changes a chat made in order (each turn and each
/// restore), and returns how it gets back to what it was before the first of them; sorted by path.
///
/// [now] has the files as they are. A file whose state does not follow from one step to the next,
/// or from the last one to [now], was changed by somebody else in between. A file that is already
/// what it was is left out. The content of [missing] files is no longer kept. The files [shared]
/// were changed while another chat worked too, so they count as changed by somebody else.
List<RestoreEntry> planRestore({
  required List<Map<String, SnapshotChange>> steps,
  required Map<String, SnapshotFile> now,
  Set<SnapshotFile> missing = const <SnapshotFile>{},
  Set<String> shared = const <String>{},
}) {
  final targets = <String, SnapshotFile?>{};
  final last = <String, SnapshotFile?>{};
  final changedSince = <String>{...shared};
  for (final step in steps) {
    for (final MapEntry(key: path, value: (:before, :after)) in step.entries) {
      if (!targets.containsKey(path)) {
        targets[path] = before;
      } else if (SnapshotFile.differ(last[path], before)) {
        changedSince.add(path);
      }
      last[path] = after;
    }
  }
  return <RestoreEntry>[
    for (final path in targets.keys.toList()..sort())
      if (SnapshotFile.differ(targets[path], now[path]))
        RestoreEntry(
          path: path,
          target: targets[path],
          now: now[path],
          changedSince: changedSince.contains(path) || SnapshotFile.differ(last[path], now[path]),
          isKept: !missing.contains(targets[path]),
        ),
  ];
}
