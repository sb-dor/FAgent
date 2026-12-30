import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/code_view/controller/code_actions_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/widgets/code_actions_menu.dart';
import 'package:flutter_code_agent/code_view/widgets/code_light_bulb.dart';
import 'package:flutter_code_agent/code_view/widgets/code_line_numbers.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/memory_dart_analysis_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const root = '/p';
  const main = '$root/lib/main.dart';
  const pubspec = '$root/pubspec.yaml';
  const outside = '/sdk/lib/row.dart';
  final source = 'class Page {\n  build() {\n    return x;\n  }\n}\n${'// more\n' * 200}// end';

  /// Lines with a diagnostic.
  const problems = <int>[2, 8, 150];

  late MemoryDartAnalysisRepository analysis;
  late CodeWorkspace workspace;

  /// The questions of the bulb and, `false`, those of the menu.
  late List<bool> asked;

  setUp(() {
    asked = <bool>[];
    analysis = MemoryDartAnalysisRepository()
      ..onCodeActions = (path, text, range, forBulb) {
        asked.add(forBulb);
        return <DartCodeAction>[
          DartCodeAction(
            title: 'Import x',
            group: DartActionGroup.fix,
            edit: DartWorkspaceEdit.fromJson(<String, Object?>{
              'changes': <String, Object?>{'file://$path': <Object?>[]},
            }),
          ),
        ];
      };
  });

  /// Lets answers and reads arrive; takes 60 ms of the test's clock.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// Opens [path] with the caret on [index] and [problems] reported.
  Future<CodeDocument> pump(
    WidgetTester tester, {
    String path = main,
    int index = 2,
    int offset = 6,
  }) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    workspace = CodeWorkspace(
      projectId: 1,
      root: root,
      files: MemoryCodeFilesRepository(
        files: <String, String>{main: source, pubspec: 'name: p\n', outside: 'class Row {}\n'},
      ),
      state: MemoryCodeViewStateRepository(),
      analysis: analysis,
    );
    await tester.pumpWidget(testApp(CodeView(workspace: workspace, onOpenExternally: (_) {})));
    final document = (await tester.runAsync(() => workspace.tabs.open(path)))!;
    await settle(tester);
    document.editing.selection = CodeLineSelection.collapsed(index: index, offset: offset);
    analysis.push(
      DartFileDiagnostics(path, <DartDiagnostic>[
        for (final line in problems)
          DartDiagnostic(
            range: LspRange(
              start: LspPosition(line: line, character: 0),
              end: LspPosition(line: line, character: 3),
            ),
            severity: DartSeverity.error,
            message: 'Undefined name',
          ),
      ]),
    );
    await settle(tester);
    return document;
  }

  Future<void> rest(WidgetTester tester) => tester.pump(CodeActionsController.bulbAfter);

  void testBulb(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, (tester) async {
        await body(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        workspace.dispose();
        await tester.pump(const Duration(seconds: 1));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  final column = find.byType(CodeLightBulb);
  final menu = find.byType(CodeActionsMenu);

  /// What a paint of [finder] draws now, with the place of each paragraph on the screen.
  List<(ui.Paragraph, Offset)> drawn(WidgetTester tester, Finder finder) {
    final canvas = TestRecordingCanvas();
    tester.renderObject(finder).paint(TestRecordingPaintingContext(canvas), Offset.zero);
    return <(ui.Paragraph, Offset)>[
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #drawParagraph)
          (
            call.invocation.positionalArguments.first as ui.Paragraph,
            tester.getTopLeft(finder) + (call.invocation.positionalArguments[1] as Offset),
          ),
    ];
  }

  /// The middle of the bulb on the screen; `null` for none.
  Offset? bulb(WidgetTester tester) => switch (drawn(tester, column)) {
    [(final icon, final at)] => at + Offset(icon.longestLine / 2, icon.height / 2),
    _ => null,
  };

  /// The middle of the number of the line [row] rows below the first one drawn.
  double middleOf(WidgetTester tester, int row) {
    final (number, at) = drawn(tester, find.byType(CodeLineNumbers))[row];
    return at.dy + number.height / 2;
  }

  Future<TestGesture> hover(WidgetTester tester, Offset at) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: at);
    await tester.pump();
    return mouse;
  }

  group('the bulb is beside its line', () {
    testBulb('300 ms after the caret stopped, left of the number, and nothing moves', (
      tester,
    ) async {
      await pump(tester);
      final code = tester.getTopRight(find.byType(DefaultCodeChunkIndicator));
      expect(bulb(tester), isNull);
      await rest(tester);

      final at = bulb(tester)!;
      expect(at.dy, moreOrLessEquals(middleOf(tester, 2), epsilon: 1));
      final rect = tester.getRect(column);
      expect(rect.width, 18);
      expect(at.dx, moreOrLessEquals(rect.center.dx, epsilon: 1));
      expect(rect.left, tester.getTopLeft(find.byType(CodeEditor)).dx);
      expect(rect.right, tester.getTopLeft(find.byType(CodeLineNumbers)).dx);
      expect(tester.getTopRight(find.byType(DefaultCodeChunkIndicator)), code);
      expect(tester.widget<CodeLightBulb>(column).fixColor, AppColors.light.warn);
    });

    testBulb('scrolled, and not when the line is out of view', (tester) async {
      final document = await pump(tester, index: 8);
      await rest(tester);
      final before = bulb(tester)!;
      final scroll = workspace.viewOf(document).scroll.verticalScroller..jumpTo(47);
      await tester.pump();
      expect(bulb(tester), before.translate(0, -47));

      // Half of the line is above the editor.
      scroll.jumpTo(before.dy - tester.getTopLeft(column).dy);
      await tester.pump(Duration.zero, EnginePhase.layout);
      expect(tester.renderObject(column).debugNeedsPaint, isTrue);
      expect(bulb(tester)!.dy, moreOrLessEquals(tester.getTopLeft(column).dy, epsilon: 1));
      expect(
        tester.renderObject(column),
        paints
          ..clipRect(rect: Offset.zero & tester.getSize(column))
          ..paragraph(),
      );

      scroll.jumpTo(1000);
      await tester.pump();
      expect(bulb(tester), isNull);
      scroll.jumpTo(0);
      await tester.pump();
      expect(bulb(tester), before);
    });

    testBulb('below a folded block', (tester) async {
      final document = await pump(tester);
      document.editing
        ..collapseChunk(0, 4)
        ..selection = const CodeLineSelection.collapsed(index: 5, offset: 0);
      expect(document.editing.codeLines.index2lineIndex(5), 8);
      await tester.pump();
      await rest(tester);
      expect(bulb(tester)!.dy, moreOrLessEquals(middleOf(tester, 5), epsilon: 1));
    });

    testBulb('with one layout of the icon, wherever it is', (tester) async {
      final document = await pump(tester);
      await rest(tester);
      final icon = drawn(tester, column).single.$1;
      document.editing.selection = const CodeLineSelection.collapsed(index: 8, offset: 0);
      await tester.pump();
      expect(bulb(tester), isNull);
      await rest(tester);
      expect(drawn(tester, column).single.$1, same(icon));
      expect(bulb(tester)!.dy, moreOrLessEquals(middleOf(tester, 8), epsilon: 1));
    });
  });

  testBulb('without a fix it is another icon, gray', (tester) async {
    final file = DartWorkspaceEdit.fromJson(const <String, Object?>{
      'changes': <String, Object?>{},
    });
    final given = analysis.onCodeActions!;
    analysis.onCodeActions = (path, text, range, forBulb) => range.start.line == 3
        ? <DartCodeAction>[
            DartCodeAction(title: 'Wrap with Center', group: DartActionGroup.change, edit: file),
          ]
        : given(path, text, range, forBulb);
    final document = await pump(tester);
    await rest(tester);
    final yellow = drawn(tester, column).single.$1;

    document.editing.selection = const CodeLineSelection.collapsed(index: 3, offset: 2);
    await tester.pump();
    await rest(tester);
    final (icon, _) = drawn(tester, column).single;
    expect(icon, isNot(same(yellow)));
    expect(bulb(tester)!.dy, moreOrLessEquals(middleOf(tester, 3), epsilon: 1));
    expect(tester.widget<CodeLightBulb>(column).changeColor, AppColors.light.muted);

    await tester.tapAt(bulb(tester)!, kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(menu, findsOneWidget);
    expect(find.text('Wrap with Center'), findsOneWidget);
  });

  group('a click on it', () {
    testBulb('opens the menu at the caret, which stays where it is', (tester) async {
      final document = await pump(tester);
      await rest(tester);
      final selection = document.editing.selection;
      final numbers = drawn(tester, find.byType(CodeLineNumbers));
      await tester.tapAt(bulb(tester)!, kind: PointerDeviceKind.mouse);
      await settle(tester);

      expect(menu, findsOneWidget);
      expect(find.text('Import x'), findsOneWidget);
      expect(asked, <bool>[true, false]);
      expect(tester.getTopLeft(menu).dy, closeTo(numbers[3].$2.dy, 2));
      await tester.pump(const Duration(seconds: 1));
      expect(menu, findsOneWidget);
      expect(document.editing.selection, selection);
      expect(bulb(tester), isNotNull);
    });

    testBulb('keeps the menu when the editor asks for the focus after the press', (tester) async {
      await pump(tester);
      await rest(tester);
      await tester.tapAt(bulb(tester)!, kind: PointerDeviceKind.mouse);
      // A frame before the future in which it asks.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      await settle(tester);
      expect(menu, findsOneWidget);
    });

    testBulb('held for a while opens it too, for the selected code', (tester) async {
      final document = await pump(tester);
      const selection = CodeLineSelection(
        baseIndex: 1,
        baseOffset: 2,
        extentIndex: 2,
        extentOffset: 6,
      );
      document.editing.selection = selection;
      await rest(tester);
      final mouse = await hover(tester, bulb(tester)!);
      await mouse.down(bulb(tester)!);
      await tester.pump(const Duration(seconds: 1));
      expect(menu, findsNothing);
      await mouse.up();
      await settle(tester);
      expect(menu, findsOneWidget);
      expect(document.editing.selection, selection);
    });

    testBulb('closes the open menu, and it stays closed', (tester) async {
      final document = await pump(tester);
      await rest(tester);
      final at = bulb(tester)!;
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(menu, findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 1));
        expect(menu, findsNothing);
      }
      await settle(tester);
      expect(menu, findsNothing);
      expect(asked, <bool>[true, false]);
      expect(workspace.viewOf(document).focus.hasPrimaryFocus, isTrue);

      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(menu, findsOneWidget);
    });

    testBulb('that is a double click moves no caret', (tester) async {
      final document = await pump(tester);
      await rest(tester);
      final selection = document.editing.selection;
      final at = bulb(tester)!;
      for (var i = 0; i < 2; i++) {
        await tester.tapAt(at, kind: PointerDeviceKind.mouse);
        await tester.pump(const Duration(milliseconds: 40));
      }
      await settle(tester);
      expect(document.editing.selection, selection);
    });

    testBulb('that is let go elsewhere, or of the right button, does nothing', (tester) async {
      final document = await pump(tester);
      await rest(tester);
      final selection = document.editing.selection;
      final at = bulb(tester)!;
      final mouse = await hover(tester, at);
      await mouse.down(at);
      await mouse.moveTo(at + const Offset(0, 60));
      await mouse.up();
      await settle(tester);
      expect(menu, findsNothing);

      await tester.tapAt(at, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(menu, findsNothing);
      expect(asked, <bool>[true]);
      expect(document.editing.selection, selection);
    });
  });

  testBulb('elsewhere the column does nothing', (tester) async {
    final document = await pump(tester);
    await rest(tester);
    final selection = document.editing.selection;
    final at = bulb(tester)!;
    for (final place in <Offset>[at + const Offset(0, 40), at - const Offset(0, 20)]) {
      await tester.tapAt(place, kind: PointerDeviceKind.mouse);
      await settle(tester);
    }
    expect(menu, findsNothing);
    expect(asked, <bool>[true]);
    expect(document.editing.selection, selection);
  });

  testBulb('the hand is over the bulb only, and gone with it', (tester) async {
    final document = await pump(tester);
    await rest(tester);
    final at = bulb(tester)!;
    final mouse = await hover(tester, at);
    MouseCursor? cursor() => RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
    expect(cursor(), SystemMouseCursors.click);

    await mouse.moveTo(at + const Offset(0, 40));
    expect(cursor(), isNot(SystemMouseCursors.click));
    await mouse.moveTo(at);
    expect(cursor(), SystemMouseCursors.click);
    document.editing.selection = const CodeLineSelection.collapsed(index: 3, offset: 0);
    await tester.pump();
    await tester.pump();
    expect(cursor(), isNot(SystemMouseCursors.click));
  });

  testBulb('a click on the line number still selects the line', (tester) async {
    final document = await pump(tester);
    await rest(tester);
    final numbers = tester.getRect(find.byType(CodeLineNumbers));
    await tester.tapAt(Offset(numbers.center.dx, bulb(tester)!.dy), kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(document.editing.selectedText, '    return x;');
    expect(menu, findsNothing);
  });

  for (final (name, path) in const <(String, String)>[
    ('a read-only file', outside),
    ('pubspec.yaml', pubspec),
  ]) {
    testBulb('$name has no column and asks nothing', (tester) async {
      await pump(tester, path: path, index: 0, offset: 0);
      await rest(tester);
      expect(find.byType(CodeLineNumbers), findsOneWidget);
      expect(column, findsNothing);
      expect(asked, isEmpty);
    });
  }

  testBulb('the bulb that comes builds nothing and paints neither the code nor the numbers', (
    tester,
  ) async {
    await pump(tester);
    var built = 0;
    final painted = <RenderObject>{};
    debugOnRebuildDirtyWidget = (_, _) => built++;
    debugOnProfilePaint = painted.add;
    try {
      await rest(tester);
    } finally {
      debugOnRebuildDirtyWidget = null;
      debugOnProfilePaint = null;
    }
    expect(bulb(tester), isNotNull);
    expect(built, 0);
    expect(painted, isNot(contains(tester.renderObject(find.byType(CodeLineNumbers)))));
    expect(painted.map((object) => '${object.runtimeType}'), isNot(contains('_CodeFieldRender')));
  });

  testBulb('a caret that moves paints the column only to take a bulb away', (tester) async {
    final document = await pump(tester);
    await rest(tester);

    /// Whether the column is painted for a caret that goes to [index].
    Future<bool> isPainted(int index) async {
      document.editing.selection = CodeLineSelection.collapsed(index: index, offset: 0);
      await tester.pump(Duration.zero, EnginePhase.layout);
      expect(tester.renderObject(find.byType(CodeLineNumbers)).debugNeedsPaint, isTrue);
      final result = tester.renderObject(column).debugNeedsPaint;
      // The rest of the frame.
      tester.binding.scheduleFrame();
      await tester.pump();
      return result;
    }

    expect(await isPainted(3), isTrue);
    expect(await isPainted(4), isFalse);
    expect(await isPainted(8), isFalse);
  });
}
