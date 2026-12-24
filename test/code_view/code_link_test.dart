import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_hover.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_signature.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/widgets/code_editor_view.dart';
import 'package:flutter_code_agent/code_view/widgets/code_find_panel.dart';
import 'package:flutter_code_agent/code_view/widgets/code_hover_card.dart';
import 'package:flutter_code_agent/code_view/widgets/code_link_line.dart';
import 'package:flutter_code_agent/code_view/widgets/code_signature_card.dart';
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
  late MemoryCodeFilesRepository files;
  late MemoryDartAnalysisRepository analysis;
  late CodeWorkspace workspace;

  setUp(() {
    files = MemoryCodeFilesRepository(
      files: <String, String>{
        main: 'void main() {\n  other(name);\n}\n',
        outside: 'class A {}\nvoid other() {}\n',
        pubspec: 'name: p\ndependencies:\n  path: any\n',
      },
    );
    analysis = MemoryDartAnalysisRepository()
      ..onHover = (path, text, position) => const DartHover(markdown: 'Docs.');
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<CodeDocument> pump(WidgetTester tester, {String path = main, bool dark = false}) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    workspace = CodeWorkspace(
      projectId: 1,
      root: root,
      files: files,
      state: MemoryCodeViewStateRepository(),
      analysis: analysis,
    );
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
        workspace.dispose();
        await tester.pump(const Duration(seconds: 1));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  final code = TextPainter(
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
  final baseline = code.computeDistanceToActualBaseline(TextBaseline.alphabetic);

  /// The right edge of the line numbers, global.
  double gutterRight(WidgetTester tester) =>
      tester.getTopRight(find.byType(DefaultCodeChunkIndicator)).dx;

  /// The global middle of [column] on [row] (no scroll).
  Offset charAt(WidgetTester tester, int row, int column) => Offset(
    gutterRight(tester) + CodeEditorView.padding + column * code.width + code.width / 2,
    tester.getTopLeft(find.byType(CodeEditor)).dy +
        CodeEditorView.padding +
        row * code.height +
        code.height / 2,
  );

  /// A mouse at [at].
  Future<TestGesture> mouse(WidgetTester tester, Offset at) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(at);
    await tester.pump();
    return gesture;
  }

  Future<void> commandDown(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    addTearDown(() async {
      if (HardwareKeyboard.instance.isMetaPressed) {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      }
    });
    await tester.pump();
  }

  Future<void> commandUp(WidgetTester tester) async {
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
  }

  final layer = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is CodeLinkLine,
  );

  /// The names with a line under them, as `row name`, read back from what is painted.
  List<String> links(WidgetTester tester) {
    final canvas = TestRecordingCanvas();
    final box = tester.renderObject<RenderCustomPaint>(layer);
    expect(box.debugNeedsPaint, isFalse);
    box.painter!.paint(canvas, box.size);
    final lines = <Rect>[
      for (final RecordedInvocation(:invocation) in canvas.invocations)
        if (invocation.memberName == #drawRect) invocation.positionalArguments.first as Rect,
    ];
    if (lines.isEmpty) {
      expect(layer, paintsNothing);
      return const <String>[];
    }
    expect(layer, paints..rect(color: tester.element(find.byType(CodeEditor)).colors.accent));
    final document = workspace.tabs.active!;
    final view = workspace.viewOf(document);
    final origin = Offset(
      gutterRight(tester) - tester.getTopLeft(find.byType(CodeEditor)).dx + CodeEditorView.padding,
      CodeEditorView.padding + codeFindPanelHeight(view.find.value),
    ).translate(-view.scroll.horizontalScroller.offset, -view.scroll.verticalScroller.offset);
    int whole(double value) {
      expect(value, closeTo(value.roundToDouble(), 0.001));
      return value.round();
    }

    return <String>[
      for (final line in lines)
        () {
          expect(line.height, 1);
          final row = whole((line.top - 2 - baseline - origin.dy) / code.height);
          final start = whole((line.left - origin.dx) / code.width);
          final end = start + whole(line.width / code.width);
          return '$row ${document.editing.codeLines[row].text.substring(start, end)}';
        }(),
    ];
  }

  MouseCursor? cursor() => RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

  testCode('the line is 1 px, two under the baseline, and stays off the line numbers and find', (
    tester,
  ) async {
    files.files[main] = '${'name ' * 100}\nsecond;';
    final document = await pump(tester);
    final editor = tester.getRect(find.byType(CodeEditor));
    final left = gutterRight(tester) - editor.left;
    const padding = CodeEditorView.padding;
    await mouse(tester, charAt(tester, 0, 1));
    await commandDown(tester);

    expect(
      layer,
      paints
        ..clipRect(rect: Rect.fromLTRB(left, 0, editor.width, editor.height))
        ..rect(
          rect: Rect.fromLTWH(left + padding, padding + baseline + 2, 4 * code.width, 1),
          color: tester.element(find.byType(CodeEditor)).colors.accent,
        ),
    );

    final view = workspace.viewOf(document);
    view.find.findMode();
    await tester.pump();
    view.scroll.horizontalScroller.jumpTo(padding + 2 * code.width);
    await tester.pump();
    final height = codeFindPanelHeight(view.find.value);
    expect(height, greaterThan(0));
    // The pointer is over the panel now; one below it is on the half-hidden name.
    expect(links(tester), isEmpty);
    await (await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      pointer: 9,
    )).moveTo(Offset(gutterRight(tester) + 1, editor.top + height + padding + code.height / 2));
    await tester.pump();
    expect(links(tester), <String>['0 name']);
    expect(layer, paints..clipRect(rect: Rect.fromLTRB(left, height, editor.width, editor.height)));
  });

  testCode('after wide characters the line is where the editor draws the name', (tester) async {
    const text = "f('👨‍👩‍👧🇫🇷🐶漢字', other);";
    files.files[main] = text;
    await pump(tester);
    final painter = TextPainter(
      text: TextSpan(text: text, style: code.text!.style),
      textDirection: TextDirection.ltr,
    )..layout();
    addTearDown(painter.dispose);
    final start = text.indexOf('other');
    final name = painter
        .getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + 5))
        .single;
    final editor = tester.getTopLeft(find.byType(CodeEditor));
    final left = gutterRight(tester) - editor.dx + CodeEditorView.padding;

    await mouse(
      tester,
      editor + Offset(left + name.right - 1, CodeEditorView.padding + code.height / 2),
    );
    await commandDown(tester);

    expect(
      layer,
      paints..rect(
        rect: Rect.fromLTWH(
          left + name.left,
          CodeEditorView.padding + baseline + 2,
          name.right - name.left,
          1,
        ),
      ),
    );
    expect(cursor(), SystemMouseCursors.click);
  });

  testCode('the editor builds no line for a link, and a scroll paints the line again', (
    tester,
  ) async {
    files.files[main] = <String>[for (var i = 0; i < 200; i++) 'name$i; other$i;'].join('\n');
    final document = await pump(tester);
    final decorator = document.decorator!;
    var builds = 0;
    document.decorator =
        ({required context, required index, required codeLine, required textSpan, required style}) {
          builds++;
          return decorator(
            context: context,
            index: index,
            codeLine: codeLine,
            textSpan: textSpan,
            style: style,
          );
        };
    final box = tester.renderObject<RenderCustomPaint>(layer);

    final pointer = await mouse(tester, charAt(tester, 1, 1));
    await commandDown(tester);
    await pointer.moveTo(charAt(tester, 1, 9));
    expect(box.debugNeedsPaint, isTrue);
    await tester.pump();
    expect(links(tester), <String>['1 other1']);
    await commandUp(tester);
    expect(builds, 0);

    await commandDown(tester);
    // Less than a line: the pointer stays on the name.
    workspace.viewOf(document).scroll.verticalScroller.jumpTo(3);
    expect(box.debugNeedsPaint, isTrue);
    await tester.pump();
    expect(links(tester), <String>['1 other1']);
  });

  for (final dark in const <bool>[false, true]) {
    testCode('⌘ down underlines the name under the resting pointer, ⌘ up removes it '
        '(${dark ? 'dark' : 'light'})', (tester) async {
      await pump(tester, dark: dark);
      await mouse(tester, charAt(tester, 1, 4));
      expect(links(tester), isEmpty);
      expect(cursor(), SystemMouseCursors.text);

      await commandDown(tester);
      expect(links(tester), <String>['1 other']);
      expect(cursor(), SystemMouseCursors.click);

      await commandUp(tester);
      expect(links(tester), isEmpty);
      expect(cursor(), SystemMouseCursors.text);
    });
  }

  testCode('the underline moves with the pointer and goes when it leaves', (tester) async {
    await pump(tester);
    final pointer = await mouse(tester, charAt(tester, 1, 4));
    await commandDown(tester);

    await pointer.moveTo(charAt(tester, 1, 9));
    await tester.pump();
    expect(links(tester), <String>['1 name']);

    await pointer.moveTo(charAt(tester, 1, 7));
    await tester.pump();
    expect(links(tester), isEmpty);
    expect(cursor(), SystemMouseCursors.text);

    await pointer.moveTo(charAt(tester, 0, 6));
    await tester.pump();
    expect(links(tester), <String>['0 main']);

    await pointer.moveTo(Offset.zero);
    await tester.pump();
    expect(links(tester), isEmpty);
  });

  testCode('no link while the window is inactive, nor after it with ⌘ up', (tester) async {
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    await pump(tester);
    final pointer = await mouse(tester, charAt(tester, 1, 4));
    await commandDown(tester);
    expect(links(tester), <String>['1 other']);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(links(tester), isEmpty);

    // The app still believes ⌘ is down: it was released in another app.
    workspace.viewOf(workspace.tabs.active!).scroll.verticalScroller.position.notifyListeners();
    await tester.pump();
    expect(links(tester), isEmpty);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await pointer.moveTo(charAt(tester, 1, 5));
    await tester.pump();
    expect(links(tester), isEmpty);
  });

  testCode('no hover card opens with ⌘ held', (tester) async {
    await pump(tester);
    final pointer = await mouse(tester, charAt(tester, 1, 4));
    // ⌘ goes down while the card is on its way.
    await tester.pump(const Duration(milliseconds: 300));
    await commandDown(tester);
    await tester.pump(const Duration(milliseconds: 550));
    await settle(tester);
    expect(find.byType(CodeHoverCard), findsNothing);

    await pointer.moveTo(charAt(tester, 1, 9));
    await tester.pump(const Duration(milliseconds: 550));
    await settle(tester);
    expect(find.byType(CodeHoverCard), findsNothing);

    await commandUp(tester);
    await pointer.moveTo(charAt(tester, 1, 10));
    await tester.pump(const Duration(milliseconds: 550));
    await settle(tester);
    expect(find.byType(CodeHoverCard), findsOneWidget);
  });

  testCode('an open hover card stays when ⌘ goes down', (tester) async {
    await pump(tester);
    final pointer = await mouse(tester, charAt(tester, 1, 4));
    await tester.pump(const Duration(milliseconds: 550));
    await settle(tester);
    expect(find.byType(CodeHoverCard), findsOneWidget);

    await commandDown(tester);
    await tester.pump(const Duration(milliseconds: 550));
    expect(find.byType(CodeHoverCard), findsOneWidget);

    await pointer.moveTo(tester.getCenter(find.byType(CodeHoverCard)));
    await tester.pump(const Duration(milliseconds: 550));
    expect(find.byType(CodeHoverCard), findsOneWidget);
    expect(links(tester), isEmpty);
  });

  testCode('scrolling moves the underline to the name now under the pointer', (tester) async {
    files.files[main] = <String>[for (var i = 0; i < 200; i++) 'name$i;'].join('\n');
    final document = await pump(tester);
    await mouse(tester, charAt(tester, 2, 1));
    await commandDown(tester);
    expect(links(tester), <String>['2 name2']);

    workspace.viewOf(document).scroll.verticalScroller.jumpTo(code.height * 10);
    await tester.pump();

    expect(links(tester), <String>['12 name12']);
  });

  testCode('below a folded block the pointed line is underlined', (tester) async {
    files.files[main] = 'void a() {\n  1;\n  2;\n}\nvoid main() {\n  other();\n}\n';
    final document = await pump(tester);
    document.editing.collapseChunk(0, 3);
    await settle(tester);

    // Two hidden lines: `other();` is line 5, on the fourth row.
    await mouse(tester, charAt(tester, 3, 4));
    await commandDown(tester);

    expect(links(tester), <String>['3 other']);
  });

  testCode('over a warning both lines show', (tester) async {
    final document = await pump(tester);
    analysis.push(
      const DartFileDiagnostics(main, <DartDiagnostic>[
        DartDiagnostic(
          range: LspRange(
            start: LspPosition(line: 1, character: 2),
            end: LspPosition(line: 1, character: 7),
          ),
          severity: DartSeverity.warning,
          message: 'Deprecated.',
        ),
      ]),
    );
    await settle(tester);
    await mouse(tester, charAt(tester, 1, 4));
    await commandDown(tester);

    expect(links(tester), <String>['1 other']);
    final context = tester.element(find.byType(CodeEditor));
    final span = document.decorator!(
      context: context,
      index: 1,
      codeLine: document.editing.codeLines[1],
      textSpan: const TextSpan(text: '  other(name);'),
      style: const TextStyle(),
    );
    final other = span.children![1] as TextSpan;
    expect(other.text, 'other');
    expect(other.style?.decorationStyle, TextDecorationStyle.wavy);
    expect(other.style?.decorationColor, context.colors.warn);
  });

  testCode('an edit that shortens the text removes the underline', (tester) async {
    files.files[main] = <String>[for (var i = 0; i < 20; i++) 'name$i;'].join('\n');
    final document = await pump(tester);
    final pointer = await mouse(tester, charAt(tester, 2, 1));
    await commandDown(tester);
    expect(links(tester), <String>['2 name2']);

    document.editing.text = 'one;\ntwo;';
    // Before the editor has laid out the new text.
    await pointer.moveTo(charAt(tester, 1, 1));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(links(tester), <String>['1 two']);

    document.editing.text = 'one;';
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(links(tester), isEmpty);
    expect(cursor(), SystemMouseCursors.text);
  });

  testCode('a drag with ⌘ held moves the underline too', (tester) async {
    await pump(tester);
    final pointer = await mouse(tester, charAt(tester, 1, 4));
    await commandDown(tester);

    await pointer.down(charAt(tester, 1, 4));
    await pointer.moveTo(charAt(tester, 1, 9));
    await tester.pump();
    expect(links(tester), <String>['1 name']);

    await pointer.up();
  });

  testCode('a read-only tab has links', (tester) async {
    final document = await pump(tester, path: outside);
    expect(document.readOnly, isTrue);
    await mouse(tester, charAt(tester, 1, 6));

    await commandDown(tester);

    expect(links(tester), <String>['1 other']);
    expect(cursor(), SystemMouseCursors.click);
  });

  testCode('pubspec.yaml has none', (tester) async {
    await pump(tester, path: pubspec);
    await mouse(tester, charAt(tester, 2, 3));

    await commandDown(tester);

    expect(links(tester), isEmpty);
    expect(cursor(), SystemMouseCursors.text);
  });

  testCode('the hover card of pubspec.yaml opens with ⌘ held, as without it', (tester) async {
    await pump(tester, path: pubspec);
    final pointer = await mouse(tester, charAt(tester, 2, 3));
    await commandDown(tester);
    await tester.pump(const Duration(milliseconds: 550));
    await settle(tester);
    expect(find.byType(CodeHoverCard), findsOneWidget);

    await pointer.moveTo(Offset.zero);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(CodeHoverCard), findsNothing);
    await pointer.moveTo(charAt(tester, 2, 3));
    await tester.pump(const Duration(milliseconds: 550));
    await settle(tester);
    expect(find.byType(CodeHoverCard), findsOneWidget);
  });

  group('with one line wider than the editor,', () {
    /// Line [long] is; every line starts with a name.
    Future<CodeDocument> pumpWide(WidgetTester tester, int long) {
      final lines = <String>[for (var i = 0; i < 200; i++) 'name$i; other$i;'];
      lines[long] += ' // ${'x' * 400}';
      files.files[main] = lines.join('\n');
      return pump(tester);
    }

    testCode('the wheel scrolls it into view and out again', (tester) async {
      final document = await pumpWide(tester, 60);
      final pointer = await mouse(tester, charAt(tester, 2, 1));
      await commandDown(tester);

      for (final step in <double>[
        ...List<double>.filled(30, 50),
        ...List<double>.filled(30, -50),
      ]) {
        await tester.sendEventToBinding(
          PointerScrollEvent(position: charAt(tester, 2, 1), scrollDelta: Offset(0, step)),
        );
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
      }

      expect(workspace.viewOf(document).scroll.verticalScroller.offset, 0);
      expect(links(tester), <String>['2 name2']);
      await pointer.moveTo(Offset.zero);
    });

    testCode('a trackpad fling passes it', (tester) async {
      final document = await pumpWide(tester, 60);
      await mouse(tester, charAt(tester, 2, 1));
      await commandDown(tester);

      await tester.trackpadFling(find.byType(CodeEditor), const Offset(0, -300), 3000);
      while (tester.binding.hasScheduledFrame &&
          workspace.viewOf(document).scroll.verticalScroller.position.isScrollingNotifier.value) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(tester.takeException(), isNull);
      expect(workspace.viewOf(document).scroll.verticalScroller.offset, greaterThan(1000));
    });

    testCode('⌘ down, a move and ⌘ up with it as the half-cut top row', (tester) async {
      final document = await pumpWide(tester, 10);
      workspace
          .viewOf(document)
          .scroll
          .verticalScroller
          .jumpTo(CodeEditorView.padding + code.height * 10.5);
      await settle(tester);
      final pointer = await mouse(tester, charAt(tester, 2, 1));

      await commandDown(tester);
      expect(tester.takeException(), isNull);
      await pointer.moveTo(charAt(tester, 2, 9));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await commandUp(tester);
      expect(tester.takeException(), isNull);
    });
  });

  testCode('opening find under a resting pointer moves the link', (tester) async {
    files.files[main] = <String>[for (var i = 0; i < 200; i++) 'name$i;'].join('\n');
    await pump(tester);
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    await mouse(tester, charAt(tester, 6, 1));
    await commandDown(tester);
    expect(links(tester), <String>['6 name6']);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();

    expect(find.byType(TextField), findsWidgets);
    final document = workspace.tabs.active!;
    final height = codeFindPanelHeight(workspace.viewOf(document).find.value);
    expect(height, greaterThan(0));
    final row = ((6.5 * code.height - height) / code.height).floor();
    expect(links(tester), <String>['$row name$row']);
  });

  testCode('no key is reported as handled, so the system gets it too', (tester) async {
    await pump(tester);
    await mouse(tester, charAt(tester, 1, 4));

    expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft), isFalse);
    await tester.pump();
    expect(links(tester), <String>['1 other']);
    expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.f5), isFalse);
    expect(await tester.sendKeyUpEvent(LogicalKeyboardKey.f5), isFalse);
    expect(await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft), isFalse);
  });

  testCode('with both ⌘ down, the link goes with the last one', (tester) async {
    await pump(tester);
    await mouse(tester, charAt(tester, 1, 4));
    await commandDown(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaRight);
    await tester.pump();

    await commandUp(tester);
    expect(links(tester), <String>['1 other']);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaRight);
    await tester.pump();
    expect(links(tester), isEmpty);
  });

  testCode('with the parameter hints open a link still shows', (tester) async {
    analysis.onSignature = (path, text, position) =>
        const DartSignature(label: 'other(int a)', parameters: <(int, int)>[(6, 11)], active: 0);
    final document = await pump(tester);
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    document.editing.selection = const CodeLineSelection.collapsed(index: 1, offset: 8);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await settle(tester);
    expect(find.byType(CodeSignatureCard).hitTestable(), findsOneWidget);

    await mouse(tester, charAt(tester, 1, 4));
    await commandDown(tester);

    expect(find.byType(CodeSignatureCard).hitTestable(), findsOneWidget);
    expect(links(tester), <String>['1 other']);
  });
}
