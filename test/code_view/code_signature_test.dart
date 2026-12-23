import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_hover.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_signature.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/widgets/code_completion_list.dart';
import 'package:flutter_code_agent/code_view/widgets/code_editor_view.dart';
import 'package:flutter_code_agent/code_view/widgets/code_hover_card.dart';
import 'package:flutter_code_agent/code_view/widgets/code_signature_card.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:flutter_code_agent/snippets/models/snippet_template.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/memory_dart_analysis_repository.dart';
import '../support/memory_snippets_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const root = '/p';
  const main = '$root/lib/main.dart';
  const other = '$root/lib/other.dart';
  const pubspec = '$root/pubspec.yaml';
  const outside = '/sdk/lib/row.dart';

  /// Height of a line of code, as the editor measures it.
  final lineHeight = (TextPainter(
    text: const TextSpan(
      text: 'M',
      style: TextStyle(
        fontFamily: AppText.monoFamily,
        fontSize: CodeEditorView.fontSize,
        height: CodeEditorView.lineHeight,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout()).height;

  /// A line in the middle of the file, with room for the card above and the list below.
  const middle = 15;

  const foo = DartSignature(
    label: 'foo(int first, {String? second})',
    parameters: <(int, int)>[(4, 13), (16, 30)],
    active: 1,
    documentation: 'Does **foo**.',
  );
  late MemoryCodeFilesRepository files;
  late MemoryDartAnalysisRepository analysis;
  late CodeWorkspace workspace;
  late DartSignature? answer;

  setUp(() {
    answer = foo;
    files = MemoryCodeFilesRepository(
      files: <String, String>{main: '\n' * 200, other: '\n', pubspec: '\n', outside: 'foo(1)\n'},
    );
    analysis = MemoryDartAnalysisRepository(
      onComplete: (path, text, position) => <DartCompletion>[
        for (final label in const <String>['String', 'StatefulWidget', 'Stack'])
          DartCompletion(label: label, kind: DartCompletionKind.classType, insertText: label),
      ],
    )..onSignature = (path, text, position) => answer;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  void caretAt(CodeDocument document, int line, [int offset = 0]) =>
      document.editing.selection = CodeLineSelection.collapsed(index: line, offset: offset);

  /// Opens [path] with the caret on [line].
  Future<CodeDocument> pump(
    WidgetTester tester, {
    String path = main,
    int line = middle,
    Size size = const Size(1280, 800),
    Locale locale = const Locale('en'),
    bool dark = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    workspace = CodeWorkspace(
      projectId: 1,
      root: root,
      files: files,
      state: MemoryCodeViewStateRepository(),
      analysis: analysis,
      snippets: MemorySnippetsRepository(
        SnippetLibrary(
          builtin: const <SnippetTemplate>[
            SnippetTemplate(
              prefixes: <String>['align'],
              description: 'An alignment',
              body: r'Main.${1|start,end,center|}, ${2:name}',
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      testApp(
        CodeView(workspace: workspace, onOpenExternally: (_) {}),
        locale: locale,
        theme: dark ? AppTheme.dark() : AppTheme.light(),
      ),
    );
    final document = (await tester.runAsync(() => workspace.tabs.open(path)))!;
    await settle(tester);
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    caretAt(document, line);
    await tester.pump();
    return document;
  }

  void testCode(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, (tester) async {
        await body(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        workspace.dispose();
        await tester.pump(const Duration(seconds: 1));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  Future<void> type(WidgetTester tester, CodeDocument document, String text) async {
    document.editing.replaceSelection(text);
    await settle(tester);
  }

  Future<void> pressTrigger(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await settle(tester);
  }

  Future<void> pressEsc(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
  }

  /// The card where the user can see it.
  final card = find.byType(CodeSignatureCard).hitTestable();
  final list = find.byType(CodeCompletionList).hitTestable();

  /// The top of [line] with nothing scrolled.
  double topOf(WidgetTester tester, int line) =>
      tester.getTopLeft(find.byType(CodeEditor)).dy + CodeEditorView.padding + line * lineHeight;

  /// The parts of the signature that are bold.
  List<String> bold(WidgetTester tester) {
    final parts = <String>[];
    tester
        .widget<RichText>(
          find.descendant(
            of: card,
            matching: find.byWidgetPredicate(
              (widget) => widget is RichText && widget.text.toPlainText() == answer!.label,
            ),
          ),
        )
        .text
        .visitChildren((span) {
          final weight = span.style?.fontWeight;
          if (span is TextSpan && span.text != null && weight != null && weight.value >= 600) {
            parts.add(span.text!);
          }
          return true;
        });
    return parts;
  }

  testCode('( opens the card above the line, the list goes below it', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'foo(');

    expect(card, findsOneWidget);
    expect(find.text(foo.label, findRichText: true), findsOneWidget);
    expect(find.text('Does foo.', findRichText: true), findsOneWidget);
    expect(tester.getBottomLeft(card).dy, moreOrLessEquals(topOf(tester, middle), epsilon: 1));

    await type(tester, document, 'S');

    expect(tester.getBottomLeft(card).dy, moreOrLessEquals(topOf(tester, middle), epsilon: 1));
    expect(tester.getTopLeft(list).dy, moreOrLessEquals(topOf(tester, middle + 1), epsilon: 1));
  });

  testCode('on the first line the card is below, and hidden while the list is open', (
    tester,
  ) async {
    final document = await pump(tester, line: 0);
    await type(tester, document, 'foo(');
    expect(tester.getTopLeft(card).dy, moreOrLessEquals(topOf(tester, 1), epsilon: 1));

    await type(tester, document, 'S');
    expect(list, findsOneWidget);
    expect(card, findsNothing);

    await pressEsc(tester);
    expect(list, findsNothing);
    expect(card, findsOneWidget);
  });

  testCode('with the list above the line the card is below, or hidden without room', (
    tester,
  ) async {
    answer = const DartSignature(label: 'foo(int first)');
    final document = await pump(tester);
    // Under this line there is room for a card of one line, not for the list.
    final room = 800 - CodeCompletionList.heightFor(3) - topOf(tester, 0);
    final low = (room / lineHeight).floor();
    caretAt(document, low);
    await tester.pump();
    await type(tester, document, 'foo(');
    expect(tester.getBottomLeft(card).dy, moreOrLessEquals(topOf(tester, low), epsilon: 1));

    await type(tester, document, 'S');
    expect(tester.getBottomLeft(list).dy, moreOrLessEquals(topOf(tester, low), epsilon: 1));
    expect(tester.getTopLeft(card).dy, moreOrLessEquals(topOf(tester, low + 1), epsilon: 1));

    answer = DartSignature(label: 'foo(int first)', documentation: 'word ' * 200);
    await type(tester, document, 't');
    expect(list, findsOneWidget);
    expect(card, findsNothing);
  });

  testCode('only the active parameter is bold', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'foo(');
    expect(bold(tester), <String>['String? second']);

    answer = const DartSignature(
      label: 'foo(int first, {String? second})',
      parameters: <(int, int)>[(4, 13), (16, 30)],
    );
    await type(tester, document, '1, ');
    expect(bold(tester), isEmpty);

    answer = const DartSignature(
      label: 'foo(int first)',
      parameters: <(int, int)>[(0, 0)],
      active: 0,
    );
    await type(tester, document, '2');
    expect(bold(tester), isEmpty);
  });

  testCode('a label longer than the card wraps', (tester) async {
    answer = DartSignature(
      label: 'foo(${List<String>.generate(20, (i) => 'int parameter$i').join(', ')})',
    );
    final document = await pump(tester);
    await type(tester, document, 'foo(');

    final size = tester.getSize(card);
    expect(size.width, lessThanOrEqualTo(CodeHoverCard.maxWidth));
    expect(size.height, greaterThan(18 * 4));
    expect(tester.takeException(), isNull);
  });

  testCode('documentation longer than the room scrolls inside the card', (tester) async {
    answer = DartSignature(label: 'foo(int first)', documentation: 'word ' * 800);
    final document = await pump(tester, size: const Size(900, 600), line: 10);
    await type(tester, document, 'foo(');

    final rect = tester.getRect(card);
    expect(rect.height, lessThanOrEqualTo(CodeHoverCard.maxHeight));
    expect(rect.bottom, lessThanOrEqualTo(600));
    expect(tester.takeException(), isNull);
  });

  testCode('Esc closes the list, then the card, then the snippet', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'align');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(document.editing.selectedText, 'start');
    await pressTrigger(tester);
    expect(list, findsOneWidget);
    expect(card, findsOneWidget);

    await pressEsc(tester);
    expect(list, findsNothing);
    expect(card, findsOneWidget);

    await pressEsc(tester);
    expect(card, findsNothing);

    // The snippet is still there: Tab goes to its next stop.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await settle(tester);
    expect(document.editing.selectedText, 'name');

    await pressEsc(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await settle(tester);
    expect(document.editing.selectedText, isNot('start'));
  });

  testCode('Esc on the card drops the list on its way', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'foo(');
    document.editing.replaceSelection('S');
    await tester.pump(const Duration(milliseconds: 10));

    await pressEsc(tester);
    await tester.pump(const Duration(seconds: 1));

    expect(card, findsNothing);
    expect(list, findsNothing);
  });

  testCode('a click outside closes it, one on the card does not', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'foo(');

    await tester.tap(card);
    await settle(tester);
    expect(card, findsOneWidget);
    await type(tester, document, '1');
    expect(document.editing.text, contains('foo(1'));
    final focused = FocusManager.instance.primaryFocus?.context;
    expect(focused?.findAncestorWidgetOfExactType<CodeEditor>(), isNotNull);

    await tester.tapAt(const Offset(5, 790));
    await settle(tester);
    expect(find.byType(CodeSignatureCard), findsNothing);
  });

  testCode('another tab closes it, for good', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'foo(');
    expect(card, findsOneWidget);

    await tester.runAsync(() => workspace.tabs.open(other));
    await settle(tester);
    expect(find.byType(CodeSignatureCard), findsNothing);

    workspace.tabs.activate(main);
    await settle(tester);
    expect(find.byType(CodeSignatureCard), findsNothing);
  });

  testCode('⇧⌘Space opens it anywhere in a call', (tester) async {
    answer = null;
    final document = await pump(tester);
    await type(tester, document, 'foo(12');
    expect(card, findsNothing);

    answer = foo;
    await pressTrigger(tester);

    expect(card, findsOneWidget);
    expect(document.editing.codeLines[middle].text, startsWith('foo(12'));
  });

  testCode('it moves with its line and hides while the line is out of view', (tester) async {
    final document = await pump(tester);
    await type(tester, document, 'foo(');
    final vertical = tester
        .widget<CodeEditorView>(find.byType(CodeEditorView))
        .scroll
        .verticalScroller;
    final before = tester.getTopLeft(card);

    vertical.jumpTo(40);
    await tester.pump();
    expect(tester.getTopLeft(card), before - const Offset(0, 40));

    vertical.jumpTo(1500);
    await tester.pump();
    expect(card, findsNothing);

    vertical.jumpTo(0);
    await tester.pump();
    expect(tester.getTopLeft(card), before);

    // A click outside closes a hidden one too.
    vertical.jumpTo(1500);
    await tester.pump();
    await tester.tapAt(const Offset(5, 790));
    vertical.jumpTo(0);
    await settle(tester);
    expect(find.byType(CodeSignatureCard), findsNothing);
  });

  testCode('a line out of view below the editor hides it too', (tester) async {
    final document = await pump(tester, line: 150);
    await settle(tester);
    await type(tester, document, 'foo(');
    expect(card, findsOneWidget);

    tester.widget<CodeEditorView>(find.byType(CodeEditorView)).scroll.verticalScroller.jumpTo(0);
    await tester.pump();

    expect(card, findsNothing);
  });

  testCode('it closes the hover card and none opens over it', (tester) async {
    analysis.onHover = (path, text, position) => const DartHover(markdown: 'Docs.');
    final document = await pump(tester);
    answer = null;
    await type(tester, document, 'foo(1)');
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    final gutter = tester.getTopRight(find.byType(DefaultCodeChunkIndicator)).dx;
    final onName = Offset(gutter + CodeEditorView.padding + 5, topOf(tester, middle) + 9);
    await gesture.moveTo(onName);
    await tester.pump(const Duration(milliseconds: 550));
    await settle(tester);
    expect(find.byType(CodeHoverCard), findsOneWidget);

    answer = foo;
    await pressTrigger(tester);
    expect(card, findsOneWidget);
    expect(find.byType(CodeHoverCard), findsNothing);

    await gesture.moveTo(onName + const Offset(9, 0));
    await tester.pump(const Duration(milliseconds: 550));
    await settle(tester);
    expect(find.byType(CodeHoverCard), findsNothing);
  });

  group('an accepted completion that leaves the caret in ()', () {
    for (final imports in const <bool>[false, true]) {
      testCode('opens it${imports ? ', with an import' : ''}', (tester) async {
        analysis.onComplete = (path, text, position) => <DartCompletion>[
          DartCompletion(
            label: 'FooBar',
            kind: DartCompletionKind.constructor,
            insertText: r'FooBar($0)',
            isSnippet: true,
            additionalEdits: <LspTextEdit>[
              if (imports)
                const LspTextEdit(
                  range: LspRange(
                    start: LspPosition(line: 0, character: 0),
                    end: LspPosition(line: 0, character: 0),
                  ),
                  newText: "import 'foo.dart';\n",
                ),
            ],
          ),
        ];
        final document = await pump(tester);
        // Another case than the entry: the text before the caret is replaced, not continued.
        await type(tester, document, 'foob');
        expect(list, findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);

        final line = middle + (imports ? 1 : 0);
        expect(document.editing.codeLines[line].text, 'FooBar()');
        expect(document.editing.selection.extentOffset, 7);
        expect(card, findsOneWidget);
      });
    }

    testCode('opens it after a click too', (tester) async {
      analysis.onComplete = (path, text, position) => const <DartCompletion>[
        DartCompletion(
          label: 'FooBar',
          kind: DartCompletionKind.constructor,
          insertText: r'FooBar($0)',
          isSnippet: true,
        ),
      ];
      final document = await pump(tester);
      await type(tester, document, 'foob');

      await tester.tap(find.text('FooBar'));
      await settle(tester);

      expect(document.editing.codeLines[middle].text, 'FooBar()');
      expect(card, findsOneWidget);
    });
  });

  testCode('( typed in a stop with a mirror on its line opens it', (tester) async {
    analysis.onComplete = (path, text, position) => const <DartCompletion>[
      DartCompletion(
        label: 'pair',
        kind: DartCompletionKind.snippet,
        insertText: r'${1:foo} $1;',
        isSnippet: true,
      ),
    ];
    final document = await pump(tester);
    await type(tester, document, 'pair');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(document.editing.selectedText, 'foo');

    await type(tester, document, 'a(');

    expect(document.editing.codeLines[middle].text, 'a( a(;');
    expect(card, findsOneWidget);
  });

  group('without the focus of the editor', () {
    /// The code view as the workspace has it: a page over it leaves it in the tree, `Offstage`.
    Future<void> showPage(WidgetTester tester, {required bool page, bool autofocus = true}) async {
      await tester.pumpWidget(
        testApp(
          Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Offstage(
                offstage: page,
                child: ExcludeFocus(
                  excluding: page,
                  child: CodeView(workspace: workspace, onOpenExternally: (_) {}),
                ),
              ),
              if (page)
                Focus(autofocus: autofocus, child: const Text('Page'))
              else
                const SizedBox.shrink(),
            ],
          ),
          theme: AppTheme.light(),
        ),
      );
      await settle(tester);
    }

    for (final autofocus in const <bool>[false, true]) {
      testCode('no card or list lies over a page${autofocus ? ' with the focus' : ''}', (
        tester,
      ) async {
        await pump(tester);
        // The view moves to another place in the tree: not within one frame.
        await tester.pumpWidget(const SizedBox.shrink());
        await showPage(tester, page: false);
        final document = workspace.tabs.active!;
        await tester.tap(find.byType(CodeEditor));
        caretAt(document, middle);
        await tester.pump();
        await type(tester, document, 'foo(');
        await type(tester, document, 'S');
        expect(card, findsOneWidget);
        expect(list, findsOneWidget);

        await showPage(tester, page: true, autofocus: autofocus);

        expect(find.text('Page'), findsOneWidget);
        expect(find.byType(CodeSignatureCard), findsNothing);
        expect(find.byType(CodeCompletionList), findsNothing);

        await showPage(tester, page: false);
        expect(find.byType(CodeSignatureCard), findsNothing);
        expect(find.byType(CodeCompletionList), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testCode('answers on their way open nothing', (tester) async {
      final document = await pump(tester);
      document.editing.replaceSelection('foo(');
      await tester.pump(const Duration(milliseconds: 10));
      FocusManager.instance.primaryFocus!.unfocus();
      await settle(tester);

      expect(find.byType(CodeSignatureCard), findsNothing);
      expect(analysis.calls.where((call) => call.$1 == 'signature'), isEmpty);
    });

    for (final body in const <String>[r'pair($0)', r'${1|start,end|}']) {
      testCode('$body inserted after a slow look-up opens nothing', (tester) async {
        final resolved = Completer<DartCompletion>();
        analysis
          ..onComplete = ((path, text, position) => <DartCompletion>[
            DartCompletion(
              label: 'pair',
              kind: DartCompletionKind.snippet,
              insertText: body,
              isSnippet: true,
              data: 1,
            ),
          ])
          ..onResolve = (item) => resolved.future;
        final document = await pump(tester);
        await type(tester, document, 'pai');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);
        FocusManager.instance.primaryFocus!.unfocus();
        await settle(tester);

        resolved.complete(
          DartCompletion(
            label: 'pair',
            kind: DartCompletionKind.snippet,
            insertText: body,
            isSnippet: true,
          ),
        );
        await settle(tester);

        expect(document.editing.codeLines[middle].text, isNot('pai'));
        expect(find.byType(CodeSignatureCard), findsNothing);
        expect(find.byType(CodeCompletionList), findsNothing);
      });
    }

    testCode('another window and back closes them, typing and the snippet go on', (tester) async {
      final document = await pump(tester);
      await type(tester, document, 'align');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      await pressTrigger(tester);
      expect(card, findsOneWidget);
      expect(list, findsOneWidget);

      final editor = FocusManager.instance.primaryFocus;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await settle(tester);
      expect(FocusManager.instance.primaryFocus, isNot(editor));
      expect(find.byType(CodeSignatureCard), findsNothing);
      expect(find.byType(CodeCompletionList), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(FocusManager.instance.primaryFocus, editor);
      expect(find.byType(CodeSignatureCard), findsNothing);
      expect(document.editing.selectedText, 'start');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await settle(tester);
      expect(document.editing.selectedText, 'name');
      await type(tester, document, 'foo(');
      expect(card, findsOneWidget);
    });
  });

  testCode('scrolled right the card stays inside the editor', (tester) async {
    final document = await pump(tester);
    await type(tester, document, '${' ' * 20}foo(${'1' * 300}');
    caretAt(document, middle, 24);
    await settle(tester);
    await pressTrigger(tester);
    tester
        .widget<CodeEditorView>(find.byType(CodeEditorView))
        .scroll
        .horizontalScroller
        .jumpTo(600);
    await tester.pump();

    expect(
      tester.getTopLeft(card).dx,
      greaterThanOrEqualTo(tester.getTopLeft(find.byType(CodeEditor)).dx),
    );
  });

  testCode('scrolled out of view it leaves Esc and the hover card alone', (tester) async {
    analysis.onHover = (path, text, position) => const DartHover(markdown: 'Docs.');
    files.put(main, '${'\n' * 60}name\n${'\n' * 100}', notify: false);
    final document = await pump(tester);
    await type(tester, document, 'align');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    await pressTrigger(tester);
    await pressEsc(tester);
    expect(list, findsNothing);
    expect(card, findsOneWidget);
    final vertical =
        tester.widget<CodeEditorView>(find.byType(CodeEditorView)).scroll.verticalScroller
          ..jumpTo(50 * lineHeight);
    await tester.pump();
    expect(card, findsNothing);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    final gutter = tester.getTopRight(find.byType(DefaultCodeChunkIndicator)).dx;
    final onName = Offset(gutter + CodeEditorView.padding + 5, topOf(tester, 10) + 9);
    await gesture.moveTo(onName);
    await tester.pump(const Duration(milliseconds: 550));
    await settle(tester);
    expect(find.byType(CodeHoverCard), findsOneWidget);

    // Back in view the two are not there together for long.
    vertical.jumpTo(0);
    await tester.pump();
    expect(card, findsOneWidget);
    await gesture.moveTo(onName + const Offset(1, 0));
    await tester.pump();
    expect(find.byType(CodeHoverCard), findsNothing);

    // The first Esc ends the snippet: Tab does not go to its next stop.
    vertical.jumpTo(50 * lineHeight);
    await tester.pump();
    await pressEsc(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await settle(tester);
    expect(document.editing.selectedText, isNot('name'));
  });

  for (final path in const <String>[outside, pubspec]) {
    testCode('$path has no parameter hints', (tester) async {
      final document = await pump(tester, path: path, line: 0);
      await pressTrigger(tester);
      await type(tester, document, 'foo(');

      expect(analysis.calls.where((call) => call.$1 == 'signature'), isEmpty);
      expect(find.byType(CodeSignatureCard), findsNothing);
    });
  }

  for (final locale in const <Locale>[Locale('en'), Locale('ru')]) {
    for (final dark in const <bool>[false, true]) {
      testCode('the card fits at 900×600 in ${locale.languageCode}, ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        final document = await pump(tester, size: const Size(900, 600), locale: locale, dark: dark);

        await type(tester, document, '${' ' * 100}foo(');

        final rect = tester.getRect(card);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(900));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
