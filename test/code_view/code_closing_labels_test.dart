import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_closing_label.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/widgets/code_closing_labels.dart';
import 'package:flutter_code_agent/code_view/widgets/code_editor_view.dart';
import 'package:flutter_code_agent/code_view/widgets/code_find_panel.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
  const outside = '/sdk/lib/a.dart';
  const code =
      'final a = Scaffold(\n' //    0
      '  child: Column(\n' //       1
      '    children: <Widget>[\n' //2
      '      b,\n' //               3
      '    ],\n' //                 4
      '  ),\n' //                   5
      ');\n'; //                    6
  const labels = <DartClosingLabel>[
    (label: 'Scaffold', line: 6),
    (label: 'Column', line: 5),
    (label: '<Widget>[]', line: 4),
  ];
  late MemoryCodeFilesRepository files;
  late MemoryDartAnalysisRepository analysis;
  late CodeViewRegistry registry;
  late CodeWorkspace workspace;

  setUp(() {
    files = MemoryCodeFilesRepository(
      files: <String, String>{main: code, outside: code, pubspec: code},
    );
    analysis = MemoryDartAnalysisRepository();
    registry = CodeViewRegistry(
      files: files,
      state: MemoryCodeViewStateRepository(),
      analysisFor: (_) => analysis,
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> publish(
    WidgetTester tester, {
    String path = main,
    List<DartClosingLabel> published = labels,
  }) async {
    analysis.pushLabels(DartFileLabels(path, published));
    await settle(tester);
  }

  Future<CodeDocument> pump(WidgetTester tester, {String path = main, bool dark = false}) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    workspace = registry.workspaceFor(projectId: 1, root: root);
    await tester.pumpWidget(
      testApp(
        CodeView(workspace: workspace, onOpenExternally: (_) {}),
        theme: dark ? AppTheme.dark() : AppTheme.light(),
      ),
    );
    final document = (await tester.runAsync(() => workspace.tabs.open(path)))!;
    await settle(tester);
    return document;
  }

  void testCode(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, (tester) async {
        await body(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        registry.dispose();
        await tester.pump(const Duration(seconds: 1));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  final character = TextPainter(
    text: const TextSpan(
      text: 'M',
      style: TextStyle(
        fontFamily: AppText.monoFamily,
        fontSize: CodeEditorView.fontSize,
        height: CodeEditorView.lineHeight,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  final layer = find.byType(CodeClosingLabels);

  double gutterWidth(WidgetTester tester) =>
      tester.getTopRight(find.byType(DefaultCodeChunkIndicator)).dx -
      tester.getTopLeft(find.byType(CodeEditor)).dx;

  /// What a paint of the labels draws now: the part of the editor it keeps to and the one it leaves
  /// out, and each text with its place.
  ({Rect? clip, Rect? without, List<(ui.Paragraph, Offset)> texts}) painted(WidgetTester tester) {
    final canvas = TestRecordingCanvas();
    final box = tester.renderObject<RenderBox>(layer);
    expect(box.debugNeedsPaint, isFalse);
    box.paint(TestRecordingPaintingContext(canvas), Offset.zero);
    Rect? clip;
    Rect? without;
    final texts = <(ui.Paragraph, Offset)>[];
    for (final RecordedInvocation(:invocation) in canvas.invocations) {
      final arguments = invocation.positionalArguments;
      if (invocation.memberName == #clipRect) {
        final rect = arguments.first as Rect;
        invocation.namedArguments[#clipOp] == ui.ClipOp.difference ? without = rect : clip = rect;
      }
      if (invocation.memberName == #drawParagraph) {
        texts.add((arguments.first as ui.Paragraph, arguments[1] as Offset));
      }
    }
    return (clip: clip, without: without, texts: texts);
  }

  /// The labels as `row:column text`, both counted from the visible text. What is drawn begins with
  /// two spaces, and is told by its length: the labels of a test differ in it.
  List<String> shown(WidgetTester tester) {
    final document = workspace.tabs.active!;
    final view = workspace.viewOf(document);
    final origin = Offset(
      gutterWidth(tester) + CodeEditorView.padding - view.scroll.horizontalScroller.offset,
      codeFindPanelHeight(view.find.value) +
          CodeEditorView.padding -
          view.scroll.verticalScroller.offset,
    );
    return <String>[
      for (final (paragraph, at) in painted(tester).texts)
        () {
          final length = (paragraph.longestLine / character.width).round() - 2;
          final text = document.labels.value.values.firstWhere((text) => text.length == length);
          final row = (at.dy - origin.dy) / character.height;
          expect(row, closeTo(row.roundToDouble(), 0.01));
          final column = ((at.dx - origin.dx) / character.width + 2).toStringAsFixed(1);
          return '${row.round()}:$column $text';
        }(),
    ];
  }

  for (final dark in const <bool>[false, true]) {
    testCode('a label stands two characters after its line, in gray, as high as the code '
        '(${dark ? 'dark' : 'light'})', (tester) async {
      final document = await pump(tester, dark: dark);
      expect(shown(tester), isEmpty);
      await publish(tester);

      expect(shown(tester), <String>[
        '4:8.0 // <Widget>[]',
        '5:6.0 // Column',
        '6:4.0 // Scaffold',
      ]);
      final style = tester.widget<CodeClosingLabels>(layer).textStyle;
      expect(style.color, tester.element(find.byType(CodeEditor)).colors.muted);
      expect(painted(tester).texts.first.$1.height, closeTo(character.height, 0.01));
      expect(document.editing.text, code);
      expect(document.dirty, isFalse);
    });
  }

  testCode('the switch hides them and brings them back', (tester) async {
    await pump(tester);
    await publish(tester);
    expect(shown(tester), hasLength(3));

    registry.closingLabels.value = false;
    await tester.pump();
    expect(shown(tester), isEmpty);

    registry.closingLabels.value = true;
    await tester.pump();
    expect(shown(tester), hasLength(3));
  });

  testCode('they move with an edit in the same frame, and with scrolling both ways', (
    tester,
  ) async {
    files.files[main] = '$code${'${'wide ' * 80}\n' * 100}';
    final document = await pump(tester);
    await publish(tester);
    document.editing.replaceSelection('\n', const CodeLineSelection.collapsed(index: 0, offset: 0));
    await tester.pump();
    const all = <String>['5:8.0 // <Widget>[]', '6:6.0 // Column', '7:4.0 // Scaffold'];
    expect(shown(tester), all);

    final CodeScrollController(:verticalScroller, :horizontalScroller) = workspace
        .viewOf(document)
        .scroll;
    final before = painted(tester).texts.first.$2;
    // Sideways alone: the editor paints again but lays nothing out.
    horizontalScroller.jumpTo(17);
    expect(tester.renderObject(layer).debugNeedsPaint, isTrue);
    await tester.pump();
    expect(shown(tester), all);
    expect(painted(tester).texts.first.$2, before - const Offset(17, 0));

    verticalScroller.jumpTo(30);
    expect(tester.renderObject(layer).debugNeedsPaint, isTrue);
    await tester.pump();
    expect(shown(tester), all);
    expect(painted(tester).texts.first.$2, before - const Offset(17, 30));

    verticalScroller.jumpTo(700);
    await tester.pump();
    expect(shown(tester), isEmpty);
  });

  testCode('only what is in view is laid out, and a text once', (tester) async {
    files.files[main] = List<String>.filled(2000, ');').join('\n');
    final document = await pump(tester);
    await publish(
      tester,
      published: <DartClosingLabel>[for (var i = 0; i < 2000; i++) (label: 'A', line: i)],
    );
    final drawn = painted(tester).texts;
    expect(drawn.length, inInclusiveRange(30, 60));
    expect(drawn.map((text) => text.$1).toSet(), hasLength(1));

    final scroller = workspace.viewOf(document).scroll.verticalScroller..jumpTo(9000);
    await tester.pump();
    expect(painted(tester).texts.first.$1, same(drawn.first.$1));

    // Of different ones a limited number is kept.
    await publish(
      tester,
      published: <DartClosingLabel>[for (var i = 0; i < 2000; i++) (label: 'A$i', line: i)],
    );
    final kept = <ui.Paragraph>{};
    for (var offset = 0.0; offset < 20000; offset += 500) {
      scroller.jumpTo(offset);
      await tester.pump();
      kept.addAll(painted(tester).texts.map((text) => text.$1));
    }
    expect(kept.length, greaterThan(CodeClosingLabels.keptTexts));
    expect(
      kept.where((paragraph) => !paragraph.debugDisposed),
      hasLength(CodeClosingLabels.keptTexts),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    expect(kept.every((paragraph) => paragraph.debugDisposed), isTrue);
  });

  testCode('they keep to the code: not over the line numbers or the find panel', (tester) async {
    final document = await pump(tester);
    await publish(tester);
    final size = tester.getSize(find.byType(CodeEditor));
    final left = gutterWidth(tester);
    final all = Rect.fromLTRB(left, 0, size.width, size.height);
    expect(painted(tester).clip, all);
    expect(painted(tester).without, isNull);

    final before = painted(tester).texts.first.$2;
    final view = workspace.viewOf(document);
    view.find.findMode();
    await tester.pump();
    final height = codeFindPanelHeight(view.find.value);
    expect(height, greaterThan(0));
    // Left of the panel scrolled code can be seen, and its labels with it.
    final panel = tester
        .getRect(find.byKey(const ValueKey<String>('code-find-panel')))
        .shift(-tester.getTopLeft(find.byType(CodeEditor)));
    expect(painted(tester).clip, all);
    expect(painted(tester).without, Rect.fromLTRB(panel.left, 0, size.width, height));
    expect(panel.bottom, lessThanOrEqualTo(height));
    expect(painted(tester).texts.first.$2, before + Offset(0, height));
    view.find.close();
    await tester.pump();
    expect(painted(tester).texts.first.$2, before);
  });

  testCode('they keep off the scrollbar while there is one', (tester) async {
    files.files[main] = '$code${'x\n' * 100}';
    final document = await pump(tester);
    await publish(tester, published: <DartClosingLabel>[(label: 'Long' * 100, line: 6)]);
    final size = tester.getSize(find.byType(CodeEditor));
    final bar = tester.widget<RawScrollbar>(
      find.byWidgetPredicate(
        (widget) =>
            widget is RawScrollbar && widget.scrollbarOrientation == ScrollbarOrientation.right,
      ),
    );
    final free = size.width - bar.thickness! - bar.crossAxisMargin;
    expect(painted(tester).clip!.right, free);
    expect(painted(tester).texts, hasLength(1));

    document.editing.text = code;
    await tester.pump();
    expect(workspace.viewOf(document).scroll.verticalScroller.position.maxScrollExtent, 0);
    expect(painted(tester).clip!.right, size.width);
  });

  testCode('they keep off the scrollbar at the bottom while there is one', (tester) async {
    // The last line in view has a label.
    files.files[main] = '${'x);\n' * 100}${'wide ' * 80}\n${'x);\n' * 100}';
    final document = await pump(tester);
    await publish(
      tester,
      published: <DartClosingLabel>[for (var i = 0; i < 200; i++) (label: 'A', line: i)],
    );
    final size = tester.getSize(find.byType(CodeEditor));
    // The code is as wide as its lines in view.
    final CodeScrollController(:horizontalScroller, :verticalScroller) = workspace
        .viewOf(document)
        .scroll;
    expect(horizontalScroller.position.maxScrollExtent, 0);
    expect(painted(tester).clip!.bottom, size.height);

    verticalScroller.jumpTo(80 * character.height);
    await tester.pump();
    expect(horizontalScroller.position.maxScrollExtent, greaterThan(0));
    final bar = tester.widget<RawScrollbar>(
      find.byWidgetPredicate(
        (widget) =>
            widget is RawScrollbar && widget.scrollbarOrientation == ScrollbarOrientation.bottom,
      ),
    );
    final free = size.height - bar.thickness! - bar.crossAxisMargin;
    final (:clip, without: _, :texts) = painted(tester);
    expect(clip!.bottom, free);
    // One would be drawn there without it.
    expect(texts.last.$2.dy + character.height, greaterThan(free));

    verticalScroller.jumpTo(0);
    await tester.pump();
    expect(horizontalScroller.position.maxScrollExtent, 0);
    expect(painted(tester).clip!.bottom, size.height);
  });

  testCode('lines added out of view that widen the line numbers move them', (tester) async {
    files.files[main] = '$code${'x\n' * 990}';
    final document = await pump(tester);
    await publish(tester);
    final left = gutterWidth(tester);
    document.editing.text = '$code${'x\n' * 1000}';
    expect(tester.renderObject(layer).debugNeedsPaint, isTrue);
    await tester.pump();
    await tester.pump();
    expect(gutterWidth(tester), greaterThan(left));
    expect(shown(tester), hasLength(3));
    expect(painted(tester).clip!.left, gutterWidth(tester));
  });

  testCode('another theme draws them in its colors', (tester) async {
    await pump(tester);
    await publish(tester);
    final light = painted(tester).texts.map((text) => text.$1).toList();
    final before = tester.widget<CodeClosingLabels>(layer).textStyle.color;

    await tester.pumpWidget(
      testApp(
        CodeView(workspace: workspace, onOpenExternally: (_) {}),
        theme: AppTheme.dark(),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<CodeClosingLabels>(layer).textStyle.color, isNot(before));
    final dark = painted(tester).texts.map((text) => text.$1).toList();
    expect(dark, hasLength(3));
    expect(dark.toSet().intersection(light.toSet()), isEmpty);
    expect(light.every((paragraph) => paragraph.debugDisposed), isTrue);
    expect(shown(tester), hasLength(3));
  });

  testCode('a folded block hides those in it; the one on its closing line stays', (tester) async {
    final document = await pump(tester);
    await publish(tester);
    document.editing.collapseChunk(1, 5);
    await tester.pump();
    expect(document.editing.codeLines.length, 5);
    expect(shown(tester), <String>['2:6.0 // Column', '3:4.0 // Scaffold']);

    document.editing.expandChunk(1);
    await tester.pump();
    expect(shown(tester), hasLength(3));
  });

  testCode('on the first line of a folded block it stands after the mark of the fold', (
    tester,
  ) async {
    final document = await pump(tester);
    await publish(tester, published: const <DartClosingLabel>[(label: 'Row', line: 1)]);
    final at = painted(tester).texts.single.$2;

    document.editing.collapseChunk(1, 5);
    await tester.pump();
    // As much further right as the editor keeps free for the mark.
    expect(painted(tester).texts.single.$2, at + const Offset(15, 0));
  });

  testCode('a click on one puts the caret at the end of the line', (tester) async {
    final document = await pump(tester);
    await publish(tester);
    final (paragraph, at) = painted(tester).texts[1];
    await tester.tapAt(
      tester.getTopLeft(layer) + at + Offset(paragraph.longestLine / 2, character.height / 2),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 500));

    final selection = document.editing.selection;
    expect(selection.isCollapsed, isTrue);
    expect((selection.extentIndex, selection.extentOffset), (5, '  ),'.length));
  });

  testCode('⌘A ⌘C copies the text without them', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pump(tester);
    await publish(tester);
    expect(shown(tester), hasLength(3));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(copied, code);
  });

  testCode('the code scrolls no further than without them', (tester) async {
    files.files[main] = '${'wide ' * 60});\n${'x\n' * 60}';
    final document = await pump(tester);
    final CodeScrollController(:verticalScroller, :horizontalScroller) = workspace
        .viewOf(document)
        .scroll;
    (double, double) extents() =>
        (horizontalScroller.position.maxScrollExtent, verticalScroller.position.maxScrollExtent);
    final before = extents();
    expect(before.$1, greaterThan(0));

    await publish(tester, published: <DartClosingLabel>[(label: 'Long' * 50, line: 0)]);
    expect(extents(), before);
    // It begins right of what is in view: nothing is drawn.
    expect(painted(tester).texts, isEmpty);
    horizontalScroller.jumpTo(before.$1);
    await tester.pump();
    expect(extents(), before);
  });

  testCode('a read-only file and pubspec.yaml have none', (tester) async {
    await pump(tester, path: pubspec);
    await publish(tester, path: pubspec);
    expect(layer, findsNothing);

    await tester.runAsync(() => workspace.navigateTo(outside));
    await settle(tester);
    expect(workspace.tabs.active!.readOnly, isTrue);
    await publish(tester, path: outside);
    expect(layer, findsNothing);
  });

  testCode('another tab and back: they are there again, moved by the edits since', (tester) async {
    final document = await pump(tester);
    await publish(tester);
    await tester.runAsync(() => workspace.tabs.open(pubspec));
    await settle(tester);
    expect(layer, findsNothing);
    document.editing.replaceSelection('\n', const CodeLineSelection.collapsed(index: 0, offset: 0));

    workspace.tabs.activate(main);
    await settle(tester);
    expect(shown(tester), hasLength(3));
    expect(shown(tester).last, '7:4.0 // Scaffold');
  });
}
