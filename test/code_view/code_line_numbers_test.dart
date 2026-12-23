import 'dart:io' as io;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/code_view/widgets/code_line_numbers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

void main() {
  const muted = TextStyle(
    fontFamily: AppText.monoFamily,
    fontSize: 13,
    height: 1.4,
    color: Color(0xFF888888),
  );
  final focused = muted.copyWith(color: const Color(0xFF000000));
  late CodeLineEditingController editing;
  late CodeScrollController scroll;

  setUpAll(() async {
    final bytes = await io.File('assets/fonts/JetBrainsMono-Regular.ttf').readAsBytes();
    final loader = FontLoader(AppText.monoFamily)
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  });

  void open(int lines, {String line = 'x'}) {
    editing = CodeLineEditingController.fromText(
      List<String>.generate(lines, (i) => line).join('\n'),
    );
    scroll = CodeScrollController();
    addTearDown(editing.dispose);
    addTearDown(scroll.verticalScroller.dispose);
    addTearDown(scroll.horizontalScroller.dispose);
  }

  /// An editor whose gutter is [CodeLineNumbers], or with [original] what re_editor ships.
  Widget editor({
    bool original = false,
    TextStyle style = muted,
    TextStyle? focusedStyle,
    double textScale = 1,
    double fontSize = 13,
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Material(
        child: CodeEditor(
          controller: editing,
          scrollController: scroll,
          autofocus: false,
          wordWrap: false,
          style: CodeEditorStyle(
            fontSize: fontSize,
            fontFamily: AppText.monoFamily,
            fontHeight: 1.4,
          ),
          indicatorBuilder: (context, editing, chunks, notifier) => RepaintBoundary(
            key: const ValueKey<String>('gutter'),
            child: original
                ? DefaultCodeLineNumber(
                    controller: editing,
                    notifier: notifier,
                    textStyle: style,
                    focusedTextStyle: focusedStyle ?? focused,
                  )
                : CodeLineNumbers(
                    controller: editing,
                    notifier: notifier,
                    textStyle: style,
                    focusedTextStyle: focusedStyle ?? focused,
                  ),
          ),
        ),
      ),
    ),
  );

  final gutter = find.byKey(const ValueKey<String>('gutter'));

  Future<(Size, Uint8List)> pixels(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(gutter);
    final data = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!.buffer.asUint8List();
    });
    return (boundary.size, data!);
  }

  /// The paragraphs a paint of the numbers draws now.
  List<ui.Paragraph> drawn(WidgetTester tester) {
    final canvas = TestRecordingCanvas();
    tester
        .renderObject(find.byType(CodeLineNumbers))
        .paint(TestRecordingPaintingContext(canvas), Offset.zero);
    return <ui.Paragraph>[
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #drawParagraph)
          call.invocation.positionalArguments.first as ui.Paragraph,
    ];
  }

  Future<void> scrollTo(WidgetTester tester, double offset) async {
    scroll.verticalScroller.jumpTo(offset);
    await tester.pump();
  }

  group('looks as the numbers of re_editor', () {
    Future<void> compare(WidgetTester tester, Future<void> Function() prepare) async {
      final looks = <(Size, Uint8List)>[];
      for (final original in <bool>[true, false]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(editor(original: original));
        await prepare();
        looks.add(await pixels(tester));
      }
      expect(looks.last.$1, looks.first.$1);
      expect(looks.last.$2.any((byte) => byte != 0), isTrue);
      expect(looks.last.$2, orderedEquals(looks.first.$2));
    }

    testWidgets('at the top, with three digits for a short file', (tester) async {
      open(9);
      await compare(tester, () => tester.pump());
    });

    testWidgets('scrolled between two lines, the focused one in its own style', (tester) async {
      open(12000);
      editing.selection = const CodeLineSelection.collapsed(index: 1005, offset: 0);
      await compare(tester, () => scrollTo(tester, 1000 * 18.2 + 7));
    });

    testWidgets('after a folded block, which counts its hidden lines', (tester) async {
      open(1);
      editing
        ..text = 'void main() {\n  a();\n  b();\n}\nlast\nmore'
        ..collapseChunk(0, 3);
      await compare(tester, () => tester.pump());
      expect(editing.codeLines.length, lessThan(editing.lineCount));
    });

    testWidgets('as the line count gets one more digit', (tester) async {
      open(999);
      await compare(tester, () async {
        editing.text = List<String>.filled(1000, 'x').join('\n');
        await tester.pump();
        await tester.pump();
      });
    });
  });

  testWidgets('a number is laid out once while it stays in view', (tester) async {
    open(500);
    await tester.pumpWidget(editor());
    final first = drawn(tester);
    expect(first.length, greaterThan(20));

    editing.replaceSelection('typed');
    await tester.pump();
    expect(drawn(tester), first);

    await scrollTo(tester, 10 * 18.2);
    final scrolled = drawn(tester);
    expect(scrolled.where(first.contains).length, greaterThan(first.length - 13));
  });

  testWidgets('moving the caret lays out the two lines it left and took', (tester) async {
    open(500);
    await tester.pumpWidget(editor());
    final before = drawn(tester);

    editing.selection = const CodeLineSelection.collapsed(index: 5, offset: 0);
    await tester.pump();
    final after = drawn(tester);

    expect(
      <int>[
        for (var i = 0; i < after.length; i++)
          if (!identical(after[i], before[i])) i,
      ],
      <int>[0, 5],
    );
  });

  testWidgets('scrolling through 20,000 lines keeps few numbers, unmounting none', (tester) async {
    open(20000);
    await tester.pumpWidget(editor());
    final seen = <ui.Paragraph>{...drawn(tester)};
    for (var line = 0; line < 19900; line += 100) {
      await scrollTo(tester, line * 18.2);
      seen.addAll(drawn(tester));
    }
    expect(seen.length, greaterThan(4000));

    int kept() => seen.where((paragraph) => !paragraph.debugDisposed).length;
    expect(kept(), inInclusiveRange(drawn(tester).length, CodeLineNumbers.keptNumbers));

    await tester.pumpWidget(const SizedBox.shrink());
    expect(kept(), 0);
  });

  testWidgets('a view with more lines than are kept still shows them all', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 18.2 * (CodeLineNumbers.keptNumbers + 60))
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    open(2000);
    await tester.pumpWidget(editor());

    final numbers = drawn(tester);
    expect(numbers.length, greaterThan(CodeLineNumbers.keptNumbers));
    expect(numbers.where((paragraph) => paragraph.debugDisposed), isEmpty);
    expect(drawn(tester), numbers);
    expect(tester.takeException(), isNull);
  });

  testWidgets('another style drops the numbers laid out in the old one', (tester) async {
    open(500);
    await tester.pumpWidget(editor());
    final old = drawn(tester);

    await tester.pumpWidget(editor(style: muted.copyWith(color: const Color(0xFFFF0000))));
    final recolored = drawn(tester);
    expect(old.where((paragraph) => !paragraph.debugDisposed), isEmpty);
    expect(recolored, hasLength(old.length));

    await tester.pumpWidget(
      editor(
        style: muted.copyWith(color: const Color(0xFFFF0000)),
        focusedStyle: focused.copyWith(color: const Color(0xFF00FF00)),
      ),
    );
    expect(recolored.where((paragraph) => !paragraph.debugDisposed), isEmpty);
    expect(drawn(tester), hasLength(old.length));
  });

  testWidgets('new system fonts drop them too', (tester) async {
    open(500);
    await tester.pumpWidget(editor());
    final old = drawn(tester);

    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/system',
      const JSONMessageCodec().encodeMessage(<String, Object?>{'type': 'fontsChange'}),
      (_) {},
    );
    await tester.pump();

    expect(old.where((paragraph) => !paragraph.debugDisposed), isEmpty);
    expect(drawn(tester), hasLength(old.length));
  });

  testWidgets('the text scale changes neither the numbers nor the code beside them', (
    tester,
  ) async {
    open(500);
    await tester.pumpWidget(editor());
    final size = tester.getSize(gutter);
    final first = drawn(tester);

    await tester.pumpWidget(editor(textScale: 2));

    expect(tester.getSize(gutter), size);
    expect(drawn(tester), first);
    expect(first.first.height, closeTo(18.2, 1));
  });

  testWidgets('a click on a number selects its line', (tester) async {
    open(500);
    await tester.pumpWidget(editor());

    await tester.tapAt(tester.getTopLeft(gutter) + const Offset(4, 5 + 3.5 * 18.2));
    await tester.pump();

    expect(editing.selection.extentIndex, 3);
    expect(editing.selectedText, 'x');
    // The editor waits for a second click.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
