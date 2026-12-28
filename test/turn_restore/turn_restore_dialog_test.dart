import 'dart:async';

import 'package:flutter_code_agent/turn_files/models/snapshot_file.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_preview.dart';
import 'package:flutter_code_agent/turn_restore/models/turn_restore_exceptions.dart';
import 'package:flutter_code_agent/turn_restore/widgets/turn_restore_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_turn_restore_repository.dart';
import '../support/test_app.dart';

const _one = SnapshotFile(mode: '100644', hash: '1');
const _two = SnapshotFile(mode: '100644', hash: '2');

const _entries = <RestoreEntry>[
  RestoreEntry(path: 'lib/back.dart', target: _one, now: _two),
  RestoreEntry(path: 'lib/gone.dart', target: _one, now: null),
  RestoreEntry(path: 'lib/lost.dart', target: _one, now: _two, isKept: false),
  RestoreEntry(path: 'lib/mine.dart', target: _one, now: _two, changedSince: true),
  RestoreEntry(path: 'lib/new.dart', target: null, now: _two),
];

void main() {
  Future<MemoryTurnRestoreRepository> open(
    WidgetTester tester, {
    List<RestoreEntry> entries = _entries,
    bool isUndo = false,
    bool isLast = true,
    int unknownTurns = 0,
    void Function(MemoryTurnRestoreRepository repository)? setUp,
  }) async {
    useDesktopView(tester);
    final repository = MemoryTurnRestoreRepository(
      next: RestorePreview(
        sessionId: 3,
        root: '/p',
        entries: entries,
        isLast: isLast,
        unknownTurns: unknownTurns,
      ),
    );
    setUp?.call(repository);
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => TurnRestoreDialog.show(context, sessionId: 3, seq: 9, isUndo: isUndo),
            child: const Text('open'),
          ),
        ),
        dependencies: testDependencies(turnRestoreRepository: repository),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return repository;
  }

  Checkbox box(WidgetTester tester, String path) => tester.widget<Checkbox>(
    find.byWidgetPredicate((widget) => widget is Checkbox && widget.semanticLabel == path),
  );

  testWidgets('lists the files and restores the selected ones', (tester) async {
    final repository = await open(tester);

    expect(repository.previews, <(int, int)>[(3, 9)]);
    expect(find.text('comes back'), findsOneWidget);
    expect(find.text('will be deleted'), findsOneWidget);
    expect(find.text('also changed elsewhere'), findsOneWidget);
    expect(find.text('old version no longer kept'), findsOneWidget);
    expect(box(tester, 'lib/mine.dart').value, isFalse);
    expect(box(tester, 'lib/lost.dart').onChanged, isNull);

    await tester.tap(find.text('lib/back.dart'));
    await tester.tap(find.text('lib/mine.dart'));
    await tester.pump();
    await tester.tap(find.text('Restore 3 files'));
    await tester.pumpAndSettle();

    expect(repository.restored, <Set<String>>[
      <String>{'lib/gone.dart', 'lib/mine.dart', 'lib/new.dart'},
    ]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('without a selected file there is nothing to press', (tester) async {
    await open(
      tester,
      entries: const <RestoreEntry>[
        RestoreEntry(path: 'a', target: _one, now: _two, changedSince: true),
      ],
    );
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
  });

  testWidgets('says when the files already are as they were', (tester) async {
    await open(tester, entries: const <RestoreEntry>[]);
    expect(find.textContaining('nothing to restore'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('an undo with nothing to decide happens at once', (tester) async {
    final repository = await open(
      tester,
      isUndo: true,
      entries: <RestoreEntry>[_entries.first, _entries.last],
    );
    expect(repository.restored, <Set<String>>[
      <String>{'lib/back.dart', 'lib/new.dart'},
    ]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('an undo asks when the chat went on or a file changed since', (tester) async {
    final repository = await open(
      tester,
      isUndo: true,
      isLast: false,
      unknownTurns: 2,
      entries: <RestoreEntry>[_entries.first],
    );
    expect(repository.restored, isEmpty);
    expect(find.text('Undo the restore?'), findsOneWidget);
    expect(find.textContaining('2 later messages have no snapshot'), findsOneWidget);
  });

  testWidgets('files that changed meanwhile: says so and lists again', (tester) async {
    final repository = await open(tester);
    repository.error = const FilesChangedException(<String>['lib/back.dart']);
    await tester.tap(find.text('Restore 3 files'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 file has changed'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(repository.previews, hasLength(2));
    expect(find.text('Restore 3 files'), findsOneWidget);
  });

  testWidgets('names the files that could not be restored', (tester) async {
    await open(
      tester,
      setUp: (repository) => repository.failed = const <String, String>{'a': 'Permission denied'},
    );
    await tester.tap(find.text('Restore 3 files'));
    await tester.pumpAndSettle();
    expect(find.text('1 file could not be restored'), findsOneWidget);
    expect(find.text('a — Permission denied'), findsOneWidget);
  });

  testWidgets('stays open while it restores', (tester) async {
    final gate = Completer<void>();
    await open(tester, setUp: (repository) => repository.gate = gate.future);
    await tester.tap(find.text('Restore 3 files'));
    await tester.pump();
    await tester.tapAt(const Offset(5, 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AlertDialog), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
