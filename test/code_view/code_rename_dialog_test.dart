import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/code_view/models/project_change.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';
import 'package:flutter_code_agent/code_view/widgets/code_rename_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/code_rename_bench.dart';
import '../support/test_app.dart';

/// The list to confirm a rename, with real keys.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const from = '/p/lib/box.dart';
  const to = '/p/lib/crate.dart';
  const three = <({String path, int places})>[
    (path: '/p/lib/page.dart', places: 7),
    (path: '/p/lib/a.dart', places: 1),
    (path: from, places: 12),
  ];

  RenamePlan plan({
    List<({String path, int places})> files = three,
    bool overrides = false,
    bool isOverrideUnknown = false,
    ({String before, String after})? superUse,
    int generated = 0,
    bool withFile = false,
    FileRenameObstacle? obstacle,
  }) => RenamePlan(
    oldName: 'Box',
    newName: 'Crate',
    files: files,
    needsList: true,
    overrides: overrides,
    isOverrideUnknown: isOverrideUnknown,
    superUse: superUse,
    generated: generated,
    change: const ProjectChange(<FileChangeStep>[]),
    changeWithFile: withFile ? const ProjectChange(<FileChangeStep>[]) : null,
    fileRename: withFile || obstacle != null ? (from: from, to: to) : null,
    obstacle: obstacle,
  );

  /// What the list gave; `asked` while it is open.
  late Object? answer;

  Future<void> open(
    WidgetTester tester,
    RenamePlan plan, {
    Locale locale = const Locale('en'),
    Size size = const Size(1280, 800),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    answer = 'asked';
    // Without the list of the time before.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => answer = await showRenameList(context, plan, root: '/p'),
            child: const Text('open'),
          ),
        ),
        locale: locale,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  void testList(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, body, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  /// Every text of the list, from the top, each line from the left.
  List<String> shown(WidgetTester tester) => <String>[
    for (final text in tester.widgetList<Text>(
      find.descendant(of: find.byType(CodeRenameDialog), matching: find.byType(Text)),
    ))
      text.data!,
  ];

  bool hasFocus(WidgetTester tester, String label) =>
      Focus.of(tester.element(find.text(label))).hasPrimaryFocus;

  testList('shows the names, the counts and the files in the order of the plan', (tester) async {
    await open(tester, plan());
    expect(shown(tester), <String>[
      'Box → Crate',
      '20 places, 3 files',
      'lib/page.dart',
      '7',
      'lib/a.dart',
      '1',
      'lib/box.dart',
      '12',
      'Cancel',
      'Rename ⏎',
    ]);
    expect(find.byType(Checkbox), findsNothing);
    expect(hasFocus(tester, 'Rename ⏎'), isTrue);
  });

  group('the answer', () {
    const renamed = (renameFile: false);
    final ways = <String, (Object?, Future<void> Function(WidgetTester tester))>{
      'Enter': (renamed, (tester) => pressKey(tester, LogicalKeyboardKey.enter)),
      'Enter of the number pad': (
        renamed,
        (tester) => pressKey(tester, LogicalKeyboardKey.numpadEnter),
      ),
      'a click on "Rename"': (
        renamed,
        (tester) => tester.tap(find.text('Rename ⏎'), kind: PointerDeviceKind.mouse),
      ),
      'Esc': (null, (tester) => pressKey(tester, LogicalKeyboardKey.escape)),
      'a click on "Cancel"': (
        null,
        (tester) => tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse),
      ),
      'a click beside the list': (
        null,
        (tester) => tester.tapAt(const Offset(5, 700), kind: PointerDeviceKind.mouse),
      ),
    };
    for (final MapEntry(key: name, value: (expected, act)) in ways.entries) {
      testList('$name: ${expected == null ? 'nothing' : 'rename'}', (tester) async {
        await open(tester, plan());
        await act(tester);
        await tester.pumpAndSettle();
        expect(find.byType(CodeRenameDialog), findsNothing);
        expect(answer, expected);
      });
    }

    testList('an Enter still held from the field confirms nothing', (tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await open(tester, plan());
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(answer, 'asked');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);

      await pressKey(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(answer, renamed);
    });

    testList('a click on a file does nothing', (tester) async {
      await open(tester, plan());
      await tester.tap(find.text('lib/a.dart'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(answer, 'asked');
    });
  });

  group('the file', () {
    testList('is renamed too unless the box is cleared', (tester) async {
      await open(tester, plan(withFile: true));
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      expect(find.text('Rename the file: box.dart → crate.dart'), findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(answer, (renameFile: true));
    });

    for (final what in const <String>['box', 'text']) {
      testList('a click on the $what clears it, and Enter still renames', (tester) async {
        await open(tester, plan(withFile: true));
        await tester.tap(
          what == 'box' ? find.byType(Checkbox) : find.textContaining('Rename the file'),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
        await pressKey(tester, LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(answer, (renameFile: false));
      });
    }

    testList('Tab reaches the box, Space clears it, Enter there renames', (tester) async {
      await open(tester, plan(withFile: true));
      for (var i = 0; i < 4; i++) {
        final box = tester.element(find.byType(Checkbox));
        if (primaryFocus!.context!.findAncestorWidgetOfExactType<Checkbox>() == box.widget) break;
        await pressKey(tester, LogicalKeyboardKey.tab);
      }
      await pressKey(tester, LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(answer, (renameFile: false));
    });

    const reasons = <FileRenameObstacle, (String, String)>{
      FileRenameObstacle.exists: (
        'crate.dart already exists: the file keeps its name',
        'crate.dart уже есть: имя файла не изменится',
      ),
      FileRenameObstacle.unsaved: (
        'The file has unsaved edits and keeps its name',
        'В файле есть несохранённые правки, его имя не изменится',
      ),
      FileRenameObstacle.parts: (
        'The file has generated parts and keeps its name',
        'У файла есть сгенерированные части, его имя не изменится',
      ),
      FileRenameObstacle.unknown: (
        'The imports could not be checked: the file keeps its name',
        'Не удалось проверить импорты: имя файла не изменится',
      ),
    };
    for (final obstacle in FileRenameObstacle.values) {
      testList('keeps its name (${obstacle.name}): a line in place of the box', (tester) async {
        final (english, russian) = reasons[obstacle]!;
        await open(tester, plan(obstacle: obstacle));
        expect(find.byType(Checkbox), findsNothing);
        expect(find.text(english), findsOneWidget);
        await pressKey(tester, LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(answer, (renameFile: false));

        await open(tester, plan(obstacle: obstacle), locale: const Locale('ru'));
        expect(find.text(russian), findsOneWidget);
      });
    }
  });

  testList('the warning, with the focus on "Cancel"', (tester) async {
    await open(tester, plan(overrides: true));
    expect(
      find.text(
        'Box overrides a method from outside the project. After the rename it no longer does.',
      ),
      findsOneWidget,
    );
    expect(hasFocus(tester, 'Cancel'), isTrue);
    // Enter does not rename here.
    expect(find.text('Rename'), findsOneWidget);
    await pressKey(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(answer, isNull);

    await open(tester, plan(overrides: true));
    await tester.tap(find.text('Rename'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(answer, (renameFile: false));
  });

  const overridden =
      'Box overrides a method from outside the project. After the rename it no longer does.';
  const overriddenRu =
      'Box переопределяет метод не из проекта. После переименования это перестанет работать.';
  for (final (name, warned, english, russian) in <(String, RenamePlan, String, String)>[
    (
      'calls of `super`',
      plan(overrides: true, withFile: true, superUse: (before: 'dispose()', after: 'close()')),
      '$overridden Calls such as super.dispose() become super.close() and may no longer compile.',
      '$overriddenRu Вызовы вроде super.dispose() станут super.close(), и код может перестать '
          'компилироваться.',
    ),
    (
      'other uses of `super`',
      plan(overrides: true, withFile: true, superUse: (before: 'value', after: 'area')),
      '$overridden Calls such as super.value become super.area and may no longer compile.',
      '$overriddenRu Вызовы вроде super.value станут super.area, и код может перестать '
          'компилироваться.',
    ),
    (
      'a check that failed',
      plan(isOverrideUnknown: true, withFile: true),
      'Could not check whether this overrides a member from outside the project.',
      'Не удалось проверить, переопределяет ли это что-то вне проекта.',
    ),
  ]) {
    testList('the warning about $name; Enter cancels, on the box too', (tester) async {
      await open(tester, warned);
      final text = find.text(english);
      expect(text, findsOneWidget);
      expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse);
      // Between the names and the files.
      expect(
        tester.getTopLeft(text).dy,
        greaterThan(tester.getTopLeft(find.text('Box → Crate')).dy),
      );
      expect(
        tester.getTopLeft(text).dy,
        lessThan(tester.getTopLeft(find.text('lib/page.dart')).dy),
      );
      expect(hasFocus(tester, 'Cancel'), isTrue);
      expect(find.text('Rename'), findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(answer, isNull);

      await open(tester, warned);
      Focus.of(
        tester.element(
          find.descendant(of: find.byType(Checkbox), matching: find.byType(CustomPaint)).first,
        ),
      ).requestFocus();
      await tester.pumpAndSettle();
      expect(primaryFocus!.context!.findAncestorWidgetOfExactType<Checkbox>(), isNotNull);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(answer, isNull);

      await open(tester, warned);
      await tester.tap(find.text('Rename'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(answer, (renameFile: true));

      await open(tester, warned, locale: const Locale('ru'));
      expect(find.text(russian), findsOneWidget);
      expect(tester.renderObject<RenderParagraph>(find.text(russian)).didExceedMaxLines, isFalse);
    });
  }

  testList('counts in English and Russian', (tester) async {
    const expected = <(int, int), (String, String)>{
      (1, 1): ('1 place, 1 file', '1 место, 1 файл'),
      (2, 2): ('2 places, 2 files', '2 места, 2 файла'),
      (5, 5): ('5 places, 5 files', '5 мест, 5 файлов'),
      (21, 1): ('21 places, 1 file', '21 место, 1 файл'),
    };
    for (final MapEntry(key: (places, files), value: (english, russian)) in expected.entries) {
      final counted = plan(
        files: <({String path, int places})>[
          (path: '/p/lib/0.dart', places: places - files + 1),
          for (var i = 1; i < files; i++) (path: '/p/lib/$i.dart', places: 1),
        ],
      );
      await open(tester, counted);
      expect(find.text(english), findsOneWidget);
      await open(tester, counted, locale: const Locale('ru'));
      expect(find.text(russian), findsOneWidget);
    }
    for (final (count, english) in const <(int, String)>[
      (1, '1 generated file: run the generator afterwards'),
      (2, '2 generated files: run the generator afterwards'),
      (5, '5 generated files: run the generator afterwards'),
    ]) {
      await open(tester, plan(generated: count));
      expect(find.text(english), findsOneWidget);
      await open(tester, plan(generated: count), locale: const Locale('ru'));
      expect(
        find.text('Сгенерированных файлов: $count. После переименования запустите генератор'),
        findsOneWidget,
      );
    }
  });

  testList('many files scroll, by the wheel and by Page Down; everything else stays', (
    tester,
  ) async {
    await open(
      tester,
      plan(
        overrides: true,
        generated: 2,
        withFile: true,
        files: <({String path, int places})>[
          for (var i = 0; i < 116; i++) (path: '/p/lib/file_$i.dart', places: 3),
        ],
      ),
    );
    expect(find.text('348 places, 116 files'), findsOneWidget);
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    expect(find.byType(Checkbox).hitTestable(), findsOneWidget);
    expect(find.text('lib/file_0.dart').hitTestable(), findsOneWidget);
    await pressKey(tester, LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(find.text('lib/file_0.dart').hitTestable(), findsNothing);
    final mouse = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(tester.getCenter(find.byType(ListView)));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 9999)));
    await tester.pumpAndSettle();
    expect(find.text('lib/file_115.dart').hitTestable(), findsOneWidget);
    expect(answer, 'asked');
  });

  testList('long names and paths, and a small window', (tester) async {
    await open(
      tester,
      RenamePlan(
        oldName: 'Long' * 40,
        newName: 'Name' * 40,
        files: <({String path, int places})>[
          (path: '/p/lib/${'folder/' * 40}file.dart', places: 1000),
          (path: '/p/lib/b.dart', places: 1),
        ],
        needsList: true,
        overrides: true,
        superUse: (before: '${'Long' * 40}()', after: '${'Name' * 40}()'),
        generated: 1,
        change: const ProjectChange(<FileChangeStep>[]),
        fileRename: (from: from, to: '/p/lib/${'name' * 40}.dart'),
        changeWithFile: const ProjectChange(<FileChangeStep>[]),
      ),
      size: const Size(420, 420),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Rename').hitTestable(), findsOneWidget);
  });
}
