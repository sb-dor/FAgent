import 'package:flutter_code_agent/turn_files/models/snapshot_file.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SnapshotFile v(String hash) => SnapshotFile(mode: '100644', hash: hash);
  SnapshotChange change(String? before, String? after) =>
      (before: before == null ? null : v(before), after: after == null ? null : v(after));
  List<RestoreEntry> plan(
    List<Map<String, SnapshotChange>> steps,
    Map<String, String> now, {
    Set<String> missing = const <String>{},
  }) => planRestore(
    steps: steps,
    now: <String, SnapshotFile>{for (final e in now.entries) e.key: v(e.value)},
    missing: <SnapshotFile>{for (final hash in missing) v(hash)},
  );

  test('a file goes back to its state before the first step that touched it', () {
    final entry = plan(
      <Map<String, SnapshotChange>>[
        <String, SnapshotChange>{'a': change('1', '2')},
        <String, SnapshotChange>{'a': change('2', '3')},
      ],
      <String, String>{'a': '3'},
    ).single;
    expect(entry.path, 'a');
    expect(entry.target, v('1'));
    expect(entry.now, v('3'));
    expect(entry.kind, RestoreKind.revert);
    expect(entry.changedSince, isFalse);
    expect(entry.selected, isTrue);
  });

  test('a created file is deleted and a deleted one comes back', () {
    final entries = plan(
      <Map<String, SnapshotChange>>[
        <String, SnapshotChange>{'new': change(null, '1'), 'gone': change('2', null)},
      ],
      <String, String>{'new': '1'},
    );
    expect(
      <(String, RestoreKind)>[for (final e in entries) (e.path, e.kind)],
      <Object>[('gone', RestoreKind.recreate), ('new', RestoreKind.delete)],
    );
  });

  test('a file that is already what it was is not listed', () {
    expect(
      plan(
        <Map<String, SnapshotChange>>[
          <String, SnapshotChange>{'a': change('1', '2'), 'b': change(null, '1')},
        ],
        <String, String>{'a': '1'},
      ),
      isEmpty,
    );
  });

  test('an edit after the last step leaves the file unselected', () {
    final entry = plan(
      <Map<String, SnapshotChange>>[
        <String, SnapshotChange>{'a': change('1', '2')},
        <String, SnapshotChange>{'b': change('1', '2')},
      ],
      <String, String>{'a': 'mine', 'b': '2'},
    ).first;
    expect(entry.changedSince, isTrue);
    expect(entry.selected, isFalse);
  });

  test('an edit between two steps leaves the file unselected', () {
    final entry = plan(
      <Map<String, SnapshotChange>>[
        <String, SnapshotChange>{'a': change('1', '2')},
        <String, SnapshotChange>{'a': change('mine', '3')},
      ],
      <String, String>{'a': '3'},
    ).single;
    expect(entry.target, v('1'));
    expect(entry.changedSince, isTrue);
  });

  test('a restore is a step like any other', () {
    final entry = plan(
      <Map<String, SnapshotChange>>[
        <String, SnapshotChange>{'a': change('1', '2')},
        <String, SnapshotChange>{'a': change('2', '3')},
        // "Restore files to before this message" of the second one.
        <String, SnapshotChange>{'a': change('3', '2')},
      ],
      <String, String>{'a': '2'},
    ).single;
    expect(entry.target, v('1'));
    expect(entry.changedSince, isFalse);
  });

  test('a version that is no longer kept cannot be chosen', () {
    final entry = plan(
      <Map<String, SnapshotChange>>[
        <String, SnapshotChange>{'a': change('1', '2')},
      ],
      <String, String>{'a': '2'},
      missing: <String>{'1'},
    ).single;
    expect(entry.isKept, isFalse);
    expect(entry.selected, isFalse);
  });
}
