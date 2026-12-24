import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/widgets/code_editor_view.dart';
import 'package:flutter_code_agent/code_view/widgets/code_references_dialog.dart';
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
  const other = '$root/lib/other.dart';
  const outside = '/sdk/lib/a.dart';
  const pubspec = '$root/pubspec.yaml';
  late MemoryCodeFilesRepository files;
  late MemoryDartAnalysisRepository analysis;
  late CodeWorkspace workspace;
  late List<LspPosition> asked;

  LspLocation at(String path, int line, int start, int end) => LspLocation(
    path: path,
    range: LspRange(
      start: LspPosition(line: line, character: start),
      end: LspPosition(line: line, character: end),
    ),
  );

  setUp(() {
    files = MemoryCodeFilesRepository(
      files: <String, String>{
        main: 'void main() {\n  other();\n}\n',
        other: 'void other() {}\n',
        outside: 'class A {}\nvoid other() {}\n',
        pubspec: 'name: p\ndependencies:\n  path: any\n',
      },
    );
    asked = <LspPosition>[];
    analysis = MemoryDartAnalysisRepository()
      ..onDefinition = (path, text, position) {
        asked.add(position);
        return <LspLocation>[at(other, 0, 5, 10)];
      };
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<CodeDocument> pump(
    WidgetTester tester, {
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
    );
    await tester.pumpWidget(
      testApp(
        CodeView(workspace: workspace, onOpenExternally: (_) {}),
        locale: locale,
        theme: dark ? AppTheme.dark() : AppTheme.light(),
      ),
    );
    final document = (await tester.runAsync(() => workspace.tabs.open(main)))!;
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

  /// The global middle of [column] on [line] (no scroll, no fold).
  Offset charAt(WidgetTester tester, int line, int column) {
    const style = TextStyle(
      fontFamily: AppText.monoFamily,
      fontSize: CodeEditorView.fontSize,
      height: CodeEditorView.lineHeight,
    );
    final painter = TextPainter(
      text: const TextSpan(text: 'M', style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final editor = tester.getTopLeft(find.byType(CodeEditor));
    final gutter = tester.getTopRight(find.byType(DefaultCodeChunkIndicator)).dx;
    return Offset(
      gutter + CodeEditorView.padding + column * painter.width + painter.width / 2,
      editor.dy + CodeEditorView.padding + line * painter.height + painter.height / 2,
    );
  }

  /// How wide a character is.
  double charWidth(WidgetTester tester) => charAt(tester, 0, 1).dx - charAt(tester, 0, 0).dx;

  /// Focuses the editor with the caret on `other` (line 1, column 3).
  Future<void> caretOnOther(WidgetTester tester) async {
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    workspace.tabs.active!.editing.selection = const CodeLineSelection.collapsed(
      index: 1,
      offset: 3,
    );
    await tester.pump();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key, {bool shift = false}) async {
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await settle(tester);
  }

  /// Presses at [from] with ⌘ (and ⇧) held and releases at [to], or at the same place.
  Future<void> commandClick(
    WidgetTester tester,
    Offset from, {
    Offset? to,
    bool shift = false,
    int buttons = kPrimaryButton,
  }) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    final click = await tester.startGesture(from, kind: PointerDeviceKind.mouse, buttons: buttons);
    if (to != null) await click.moveTo(to);
    await click.up();
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);
  }

  /// Answers as if `other` on line 1 of [main] were a declaration with [uses].
  void declareOther(List<LspLocation> uses) => analysis
    ..onDefinition = (path, text, position) {
      asked.add(position);
      return <LspLocation>[at(main, 1, 2, 7)];
    }
    ..onReferences = (path, text, position) => <LspLocation>[at(main, 1, 2, 7), ...uses];

  /// [declareOther], as a class.
  void declareClass(List<LspLocation> uses) {
    declareOther(uses);
    final name = at(main, 1, 2, 7).range;
    analysis.onDocumentSymbols = (path, text) => <DartSymbol>[
      DartSymbol(
        name: 'other',
        kind: DartSymbolKind.classLike,
        range: name,
        selectionRange: name,
        children: const <DartSymbol>[],
      ),
    ];
  }

  /// Writes a file that creates `other` on the lines [created] and names it on the lines [named],
  /// and gives those uses.
  List<LspLocation> uses(
    String path, {
    List<int> created = const <int>[],
    List<int> named = const <int>[],
  }) {
    final lines = <int>[...created, ...named];
    files.put(
      path,
      <String>[
        for (var i = 0; i < 40; i++)
          if (created.contains(i)) 'other();' else if (named.contains(i)) 'other? x;' else '',
      ].join('\n'),
      notify: false,
    );
    return <LspLocation>[for (final line in lines) at(path, line, 0, 5)];
  }

  /// F12 on `other` in [main], which shows the list.
  Future<void> openList(WidgetTester tester) async {
    await caretOnOther(tester);
    await press(tester, LogicalKeyboardKey.f12);
    expect(find.byType(CodeReferencesDialog), findsOneWidget);
  }

  /// Lets the list's route animate out.
  Future<void> closed(WidgetTester tester) async {
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CodeReferencesDialog), findsNothing);
  }

  Future<void> commandEnter(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
  }

  Finder rowList() =>
      find.descendant(of: find.byType(CodeReferencesDialog), matching: find.byType(ListView));

  /// The paths of the tabs but [main], in order.
  List<String> openedPaths() => <String>[
    for (final tab in workspace.tabs.tabs)
      if (tab.path != main) tab.path,
  ];

  /// The top of each text, which must be on screen once.
  List<double> tops(WidgetTester tester, List<String> texts) => <double>[
    for (final text in texts) tester.getTopLeft(find.text(text)).dy,
  ];

  testCode('⌘-click puts the caret on the clicked name', (tester) async {
    analysis.onDefinition = null;
    final document = await pump(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    final click = await tester.startGesture(charAt(tester, 1, 4), kind: PointerDeviceKind.mouse);
    await click.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);

    expect(document.editing.selection.extentIndex, 1);
    expect(document.editing.selection.extentOffset, inInclusiveRange(4, 5));
  });

  testCode('F12 opens the definition with the caret on the name', (tester) async {
    await pump(tester);
    await caretOnOther(tester);

    await press(tester, LogicalKeyboardKey.f12);

    expect(asked, <LspPosition>[const LspPosition(line: 1, character: 3)]);
    expect(workspace.tabs.active?.path, other);
    expect(
      workspace.tabs.active?.editing.selection,
      const CodeLineSelection.collapsed(index: 0, offset: 5),
    );
    expect(workspace.history.canGoBack, isTrue);
  });

  testCode('⌘-click opens the definition', (tester) async {
    await pump(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    final click = await tester.startGesture(charAt(tester, 1, 4), kind: PointerDeviceKind.mouse);
    await click.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);

    expect(asked, <LspPosition>[const LspPosition(line: 1, character: 4)]);
    expect(workspace.tabs.active?.path, other);
  });

  final gestures = <String, Future<void> Function(WidgetTester tester)>{
    '⌘-click': (tester) => commandClick(tester, charAt(tester, 1, 4)),
    'F12': (tester) async {
      await caretOnOther(tester);
      await press(tester, LogicalKeyboardKey.f12);
    },
  };
  for (final MapEntry(key: name, value: jump) in gestures.entries) {
    testCode('$name on a declaration with one use opens the use', (tester) async {
      declareOther(<LspLocation>[at(other, 0, 5, 10)]);
      await pump(tester);

      await jump(tester);

      expect(find.byType(CodeReferencesDialog), findsNothing);
      expect(workspace.tabs.active?.path, other);
      expect(
        workspace.tabs.active?.editing.selection,
        const CodeLineSelection.collapsed(index: 0, offset: 5),
      );
    });

    testCode('$name on a declaration with two uses lists them', (tester) async {
      declareOther(<LspLocation>[at(other, 0, 5, 10), at(outside, 1, 5, 10)]);
      await pump(tester);

      await jump(tester);

      expect(find.text('References to other (2)'), findsOneWidget);
      expect(workspace.tabs.active?.path, main);
    });

    testCode('$name on a declaration without uses says so', (tester) async {
      declareOther(const <LspLocation>[]);
      await pump(tester);

      await jump(tester);

      expect(find.text('No references'), findsOneWidget);
    });
  }

  testCode('⇧⌘-click opens the class of the name and selects nothing', (tester) async {
    final types = <LspPosition>[];
    analysis.onTypeDefinition = (path, text, position) {
      types.add(position);
      return <LspLocation>[at(outside, 0, 6, 7)];
    };
    final document = await pump(tester);
    document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 1);
    await tester.pump();

    await commandClick(tester, charAt(tester, 1, 4), shift: true);

    expect(types, <LspPosition>[const LspPosition(line: 1, character: 4)]);
    expect(asked, isEmpty);
    expect(workspace.tabs.active?.path, outside);
    expect(document.editing.selection.isCollapsed, isTrue);
    expect(document.editing.selection.extentIndex, 1);
    expect(document.editing.selection.extentOffset, inInclusiveRange(4, 5));
  });

  testCode('⇧⌘-click on a name without a class says so', (tester) async {
    await pump(tester);

    await commandClick(tester, charAt(tester, 1, 4), shift: true);

    expect(find.text('No class found'), findsOneWidget);
    expect(workspace.tabs.active?.path, main);
  });

  testCode('⇧⌘-click with several classes lists them', (tester) async {
    analysis.onTypeDefinition = (path, text, position) => <LspLocation>[
      at(outside, 0, 6, 7),
      at(other, 0, 5, 10),
    ];
    await pump(tester);

    await commandClick(tester, charAt(tester, 1, 4), shift: true);

    expect(find.text('Classes of other (2)'), findsOneWidget);
  });

  testCode('a drag with ⌘ held that ends on a name selects text and opens nothing', (tester) async {
    final document = await pump(tester);
    final from = charAt(tester, 0, 6);

    for (final to in <Offset>[charAt(tester, 1, 4), from + const Offset(100, 0)]) {
      document.editing.selection = const CodeLineSelection.collapsed(index: 2, offset: 0);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
      final drag = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
      for (var step = 1; step <= 5; step++) {
        await drag.moveTo(Offset.lerp(from, to, step / 5)!);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await drag.up();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
      await settle(tester);

      expect(document.editing.selection.isCollapsed, isFalse);
    }

    expect(asked, isEmpty);
    expect(workspace.tabs.active?.path, main);
  });

  testCode('a ⌘-click asks for a frame, so it starts at once', (tester) async {
    await pump(tester);
    // What animates when the view appears is over.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    final click = await tester.startGesture(charAt(tester, 1, 4), kind: PointerDeviceKind.mouse);
    // The frames of the caret are drawn while the button is still down.
    for (var i = 0; i < 20 && tester.binding.hasScheduledFrame; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(tester.binding.hasScheduledFrame, isFalse);
    await click.up();

    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(asked, <LspPosition>[const LspPosition(line: 1, character: 4)]);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);
  });

  for (final shift in const <bool>[false, true]) {
    testCode('${shift ? '⇧⌘' : '⌘'}-click in pubspec.yaml asks for the definition', (tester) async {
      final types = <LspPosition>[];
      analysis.onTypeDefinition = (path, text, position) {
        types.add(position);
        return const <LspLocation>[];
      };
      await pump(tester);
      final document = (await tester.runAsync(() => workspace.tabs.open(pubspec)))!;
      await settle(tester);
      document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 1);
      await tester.pump();

      await commandClick(tester, charAt(tester, 2, 4), shift: shift);

      expect(asked, <LspPosition>[const LspPosition(line: 2, character: 4)]);
      expect(types, isEmpty);
      expect(workspace.tabs.active?.path, other);
      // ⇧ extends the selection to the click there, as ever.
      expect(document.editing.selection.isCollapsed, !shift);
      expect(document.editing.selection.extentIndex, 2);
    });
  }

  testCode('a ⌘-click with a hand that shakes a little still opens', (tester) async {
    await pump(tester);

    final from = charAt(tester, 1, 4);
    await commandClick(tester, from, to: from + const Offset(1, 1));

    expect(workspace.tabs.active?.path, other);
  });

  testCode('⌘ pressed after the button, or with another button, opens nothing', (tester) async {
    await pump(tester);

    final click = await tester.startGesture(charAt(tester, 1, 4), kind: PointerDeviceKind.mouse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await click.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);
    await commandClick(tester, charAt(tester, 1, 4), buttons: kMiddleMouseButton);

    expect(asked, isEmpty);
  });

  testCode('⌘-click past the end of a line asks nothing', (tester) async {
    await pump(tester);

    await commandClick(tester, charAt(tester, 1, 30));

    expect(asked, isEmpty);
    expect(workspace.tabs.active?.path, main);
  });

  testCode('⌘-click below a folded block asks for the line of the clicked name', (tester) async {
    files.files[main] = 'void a() {\n  1;\n  2;\n}\nvoid main() {\n  other();\n}\n';
    final document = await pump(tester);
    document.editing.collapseChunk(0, 3);
    await settle(tester);

    // Two hidden lines: `other();` is line 5, on the fourth row.
    await commandClick(tester, charAt(tester, 3, 4));

    expect(asked, <LspPosition>[const LspPosition(line: 5, character: 4)]);
    expect(workspace.tabs.active?.path, other);
  });

  testCode('⌘-click at the right edge asks for the clicked character', (tester) async {
    files.files[main] = 'other();' * 100;
    final document = await pump(tester);
    final width = charAt(tester, 0, 1).dx - charAt(tester, 0, 0).dx;
    final right = tester.getTopRight(find.byType(CodeEditor)).dx - CodeEditorView.padding;
    final column = (right - charAt(tester, 0, 0).dx) ~/ width;

    analysis.onDefinition = (path, text, position) {
      asked.add(position);
      return const <LspLocation>[];
    };
    await commandClick(tester, charAt(tester, 0, column));

    // The press scrolled the caret away from the edge; the click is about what was there before.
    expect(workspace.viewOf(document).scroll.horizontalScroller.offset, greaterThan(0));
    expect(asked, <LspPosition>[LspPosition(line: 0, character: column)]);
  });

  testCode('⌘-click after wide characters asks about the name under the pointer', (tester) async {
    const before = "  f('👨‍👩‍👧🇫🇷🐶漢字', ";
    files.files[main] = 'void main() {\n${before}other);\n}\n';
    analysis.onDefinition = (path, text, position) {
      asked.add(position);
      return const <LspLocation>[];
    };
    final document = await pump(tester);
    final painter = TextPainter(
      text: const TextSpan(
        text: '${before}other);',
        style: TextStyle(
          fontFamily: AppText.monoFamily,
          fontSize: CodeEditorView.fontSize,
          height: CodeEditorView.lineHeight,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    addTearDown(painter.dispose);
    final origin = charAt(tester, 1, 0) - Offset(charWidth(tester) / 2, 0);

    for (var i = 0; i < 5; i++) {
      final character = before.length + i;
      final box = painter
          .getBoxesForSelection(TextSelection(baseOffset: character, extentOffset: character + 1))
          .single;
      asked.clear();
      // In its left half, so that the editor puts the caret before it.
      await commandClick(tester, origin + Offset(box.left + (box.right - box.left) / 4, 0));

      expect(document.editing.selection.extentOffset, character);
      expect(asked.first, LspPosition(line: 1, character: character));
    }
  });

  testCode('a definition outside the project opens a read-only tab', (tester) async {
    analysis.onDefinition = (path, text, position) => <LspLocation>[at(outside, 1, 5, 10)];
    await pump(tester);
    await caretOnOther(tester);

    await press(tester, LogicalKeyboardKey.f12);

    expect(workspace.tabs.active?.path, outside);
    expect(workspace.tabs.active?.readOnly, isTrue);
    expect(
      workspace.tabs.active?.editing.selection,
      const CodeLineSelection.collapsed(index: 1, offset: 5),
    );
  });

  testCode('two definitions open the list; Enter opens the highlighted one', (tester) async {
    analysis.onDefinition = (path, text, position) => <LspLocation>[
      at(outside, 1, 5, 10),
      at(other, 0, 5, 10),
    ];
    await pump(tester);
    await caretOnOther(tester);

    await press(tester, LogicalKeyboardKey.f12);

    expect(find.text('Definitions of other (2)'), findsOneWidget);
    // Project files first.
    expect(
      tester.getTopLeft(find.text('lib/other.dart:1')).dy,
      lessThan(tester.getTopLeft(find.textContaining('a.dart:2')).dy),
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    // The dialog's route animates out.
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CodeReferencesDialog), findsNothing);
    expect(workspace.tabs.active?.path, other);
  });

  testCode('⇧F12 lists references: project files first, filter narrows, Esc closes', (
    tester,
  ) async {
    analysis.onReferences = (path, text, position) => <LspLocation>[
      at(outside, 1, 5, 10),
      at(other, 0, 5, 10),
      at(main, 1, 2, 7),
    ];
    await pump(tester);
    await caretOnOther(tester);

    await press(tester, LogicalKeyboardKey.f12, shift: true);

    expect(find.text('References to other (3)'), findsOneWidget);
    final rows = <String>['lib/main.dart:2', 'lib/other.dart:1'];
    expect(
      tester.getTopLeft(find.text(rows[0])).dy,
      lessThan(tester.getTopLeft(find.text(rows[1])).dy),
    );
    expect(find.textContaining('a.dart:2'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'main.dart');
    await settle(tester);
    expect(find.text('lib/main.dart:2'), findsOneWidget);
    expect(find.text('lib/other.dart:1'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CodeReferencesDialog), findsNothing);
    expect(workspace.tabs.active?.path, main);
  });

  testCode('no definition shows the message for 2 s', (tester) async {
    analysis.onDefinition = (path, text, position) => const <LspLocation>[];
    await pump(tester);
    await caretOnOther(tester);

    await press(tester, LogicalKeyboardKey.f12);

    expect(find.text('No definition found'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2100));
    expect(find.text('No definition found'), findsNothing);
  });

  testCode('no references shows its message', (tester) async {
    await pump(tester);
    await caretOnOther(tester);

    await press(tester, LogicalKeyboardKey.f12, shift: true);

    expect(find.text('No references'), findsOneWidget);
  });

  testCode('a definition in a deleted file shows the message', (tester) async {
    analysis.onDefinition = (path, text, position) => <LspLocation>[
      at('$root/lib/gone.dart', 0, 0, 1),
    ];
    await pump(tester);
    await caretOnOther(tester);

    await press(tester, LogicalKeyboardKey.f12);

    expect(find.text('No definition found'), findsOneWidget);
    expect(workspace.tabs.active?.path, main);
  });

  testCode('a definition answer after the caret moved is dropped', (tester) async {
    final answer = Completer<List<LspLocation>>();
    analysis.onDefinition = (path, text, position) => answer.future;
    final document = await pump(tester);
    await caretOnOther(tester);
    await press(tester, LogicalKeyboardKey.f12);

    document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 1);
    answer.complete(<LspLocation>[at(other, 0, 5, 10)]);
    await settle(tester);

    expect(workspace.tabs.active?.path, main);
    expect(find.text('No definition found'), findsNothing);
  });

  for (final locale in const <Locale>[Locale('en'), Locale('ru')]) {
    testCode('the references dialog fits at 900×600 in ${locale.languageCode}', (tester) async {
      analysis.onReferences = (path, text, position) => <LspLocation>[
        for (var i = 0; i < 40; i++) at(other, 0, 5, 10),
        at(outside, 1, 5, 10),
      ];
      await pump(tester, size: const Size(900, 600), locale: locale);
      await caretOnOther(tester);

      await press(tester, LogicalKeyboardKey.f12, shift: true);

      expect(find.byType(CodeReferencesDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testCode('completion cannot edit a read-only tab', (tester) async {
    analysis.onComplete = (path, text, position) => const <DartCompletion>[
      DartCompletion(label: 'int', kind: DartCompletionKind.keyword, insertText: 'int'),
    ];
    await pump(tester);
    await tester.runAsync(() => workspace.tabs.open(outside));
    await settle(tester);
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);

    expect(workspace.tabs.active?.path, outside);
    expect(workspace.tabs.active?.editing.text, 'class A {}\nvoid other() {}\n');
  });

  testCode('a read-only tab shows its package label on the tab', (tester) async {
    await pump(tester);
    await tester.runAsync(() => workspace.tabs.open(outside));
    await settle(tester);

    // No package_config.json here: the label is the path.
    expect(find.text(outside), findsOneWidget);
  });

  testCode('↓ past the visible rows scrolls the highlighted one into view', (tester) async {
    analysis.onReferences = (path, text, position) => <LspLocation>[
      for (var i = 0; i < 30; i++) at('$root/lib/f${'$i'.padLeft(2, '0')}.dart', 0, 0, 1),
    ];
    await pump(tester);
    await caretOnOther(tester);
    await press(tester, LogicalKeyboardKey.f12, shift: true);

    for (var i = 0; i < 25; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await settle(tester);

    final dialog = tester.getRect(find.byType(CodeReferencesDialog));
    final row = find.text('lib/f25.dart:1');
    expect(row, findsOneWidget);
    expect(tester.getRect(row).bottom, lessThanOrEqualTo(dialog.bottom));
    expect(tester.getRect(row).top, greaterThanOrEqualTo(dialog.top));
  });

  const a = '$root/lib/a.dart';
  const b = '$root/lib/b.dart';

  testCode('the uses of a class are grouped, creations first', (tester) async {
    declareClass(<LspLocation>[
      ...uses(a, named: <int>[3]),
      ...uses(b, created: <int>[1, 5]),
    ]);
    await pump(tester);
    await openList(tester);

    final shown = tops(tester, <String>[
      'Created',
      'lib/b.dart:2',
      'lib/b.dart:6',
      'Other uses',
      'lib/a.dart:4',
    ]);
    expect(shown, List<double>.of(shown)..sort());

    // The headings are not rows: two steps down is the third row.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await closed(tester);
    expect(workspace.tabs.active?.path, a);
    expect(
      workspace.tabs.active?.editing.selection,
      const CodeLineSelection.collapsed(index: 3, offset: 0),
    );
    expect(openedPaths(), <String>[a]);
  });

  testCode('a group without rows has no heading', (tester) async {
    declareClass(<LspLocation>[
      ...uses(a, named: <int>[3]),
      ...uses(b, created: <int>[1, 5]),
    ]);
    await pump(tester);
    await openList(tester);

    await tester.enterText(find.byType(TextField), 'b.dart');
    await settle(tester);
    expect(find.text('Created'), findsOneWidget);
    expect(find.text('Other uses'), findsNothing);

    await tester.enterText(find.byType(TextField), 'a.dart');
    await settle(tester);
    expect(find.text('Created'), findsNothing);
    expect(find.text('Other uses'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'nothing');
    await settle(tester);
    expect(find.text('Created'), findsNothing);
    expect(find.text('Other uses'), findsNothing);
  });

  testCode('a name that is not a class has no groups', (tester) async {
    declareOther(<LspLocation>[
      ...uses(a, named: <int>[3]),
      ...uses(b, created: <int>[1, 5]),
    ]);
    await pump(tester);
    await openList(tester);

    expect(find.text('Created'), findsNothing);
    expect(find.text('Other uses'), findsNothing);
    final shown = tops(tester, <String>['lib/a.dart:4', 'lib/b.dart:2', 'lib/b.dart:6']);
    expect(shown, List<double>.of(shown)..sort());
  });

  testCode('↓ and ↑ reveal the highlighted row below and above the headings', (tester) async {
    declareClass(<LspLocation>[
      ...uses(a, named: <int>[for (var i = 0; i < 20; i++) i]),
      ...uses(b, created: <int>[for (var i = 0; i < 10; i++) i]),
    ]);
    await pump(tester);
    await openList(tester);
    final list = tester.getRect(rowList());

    for (var i = 0; i < 15; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await settle(tester);
    // Ten created rows, then the sixth other one.
    final row = tester.getRect(
      find.ancestor(of: find.text('lib/a.dart:6'), matching: find.byType(InkWell)),
    );
    expect(row.height, 44);
    expect(row.bottom, moreOrLessEquals(list.bottom));

    for (var i = 0; i < 15; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    }
    await settle(tester);
    expect(tester.getRect(find.text('Created')).top, greaterThanOrEqualTo(list.top));
  });

  final openAlls = <String, Future<void> Function(WidgetTester tester)>{
    'the button': (tester) => tester.tap(find.text('Open all')),
    '⌘Enter': commandEnter,
  };
  for (final MapEntry(key: name, value: openAll) in openAlls.entries) {
    testCode('$name opens every file at its first shown row, the first one active', (tester) async {
      declareClass(<LspLocation>[
        ...uses(a, named: <int>[3, 7]),
        ...uses(b, created: <int>[5], named: <int>[1]),
      ]);
      await pump(tester);
      await openList(tester);
      expect(find.byTooltip('⌘Enter'), findsOneWidget);

      await openAll(tester);
      await closed(tester);

      expect(openedPaths(), <String>[b, a]);
      expect(workspace.tabs.active?.path, b);
      expect(workspace.tabs.tabs.map((tab) => tab.editing.selection.extentIndex), <int>[1, 5, 3]);
    });

    testCode('$name opens only the files the filter leaves', (tester) async {
      declareClass(<LspLocation>[
        ...uses(a, named: <int>[3]),
        ...uses(b, created: <int>[5]),
      ]);
      await pump(tester);
      await openList(tester);
      await tester.enterText(find.byType(TextField), 'a.dart');
      await settle(tester);

      await openAll(tester);
      await closed(tester);

      expect(openedPaths(), <String>[a]);
    });

    testCode('$name does nothing without matches', (tester) async {
      declareClass(<LspLocation>[
        ...uses(a, named: <int>[3]),
        ...uses(b, created: <int>[5]),
      ]);
      await pump(tester);
      await openList(tester);
      await tester.enterText(find.byType(TextField), 'nothing');
      await settle(tester);
      expect(
        tester
            .widget<TextButton>(
              find.ancestor(of: find.text('Open all'), matching: find.byType(TextButton)),
            )
            .onPressed,
        isNull,
      );

      await openAll(tester);
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(CodeReferencesDialog), findsOneWidget);
      expect(openedPaths(), isEmpty);
    });
  }

  testCode('⌘Enter works with the focus on a row too', (tester) async {
    declareOther(<LspLocation>[
      ...uses(a, named: <int>[3]),
      ...uses(b, named: <int>[5]),
    ]);
    await pump(tester);
    await openList(tester);
    Focus.of(tester.element(find.text('lib/b.dart:6'))).requestFocus();
    await tester.pump();

    await commandEnter(tester);
    await closed(tester);

    expect(openedPaths(), <String>[a, b]);
  });

  testCode('of 21 files the first 20 open', (tester) async {
    final paths = <String>[for (var i = 0; i < 21; i++) '$root/lib/f${'$i'.padLeft(2, '0')}.dart'];
    declareOther(<LspLocation>[
      for (final path in paths) ...uses(path, named: <int>[0, 2]),
    ]);
    await pump(tester);
    await openList(tester);
    expect(find.text('Open all'), findsNothing);

    await tester.tap(find.text('Open the first 20'));
    await closed(tester);

    expect(openedPaths(), paths.take(20));
    expect(workspace.tabs.active?.path, paths.first);
  });

  testCode('Open all skips a missing file and shows the next one', (tester) async {
    declareOther(<LspLocation>[
      at('$root/lib/0.dart', 0, 0, 5),
      ...uses(a, named: <int>[3]),
      ...uses(b, named: <int>[5]),
    ]);
    await pump(tester);
    await openList(tester);

    await commandEnter(tester);
    await closed(tester);

    expect(openedPaths(), <String>[a, b]);
    expect(workspace.tabs.active?.path, a);
  });

  testCode('Open all of missing files says so and leaves no history', (tester) async {
    declareOther(<LspLocation>[at('$root/lib/0.dart', 0, 0, 5), at('$root/lib/1.dart', 0, 0, 5)]);
    await pump(tester);
    await openList(tester);

    await commandEnter(tester);
    await closed(tester);

    expect(find.text('No references'), findsOneWidget);
    expect(workspace.history.canGoBack, isFalse);
    expect(workspace.tabs.tabs, hasLength(1));
  });

  testCode('Open all keeps the edits of an unsaved tab', (tester) async {
    declareOther(<LspLocation>[
      ...uses(a, named: <int>[3]),
      ...uses(b, named: <int>[5]),
    ]);
    await pump(tester);
    final edited = (await tester.runAsync(() => workspace.tabs.open(b)))!;
    edited.editing.replaceSelection('mine');
    final text = edited.editing.text;
    workspace.tabs.activate(main);
    await settle(tester);
    await openList(tester);

    await commandEnter(tester);
    await closed(tester);

    expect(workspace.tabs.tabs, contains(same(edited)));
    expect(edited.editing.text, text);
    expect(edited.dirty, isTrue);
    expect(edited.editing.selection, const CodeLineSelection.collapsed(index: 5, offset: 0));
  });

  group('while the rows are read', () {
    late Completer<void> gate;

    /// Asks for the list with F12 or ⇧F12; the read of [a] waits for [gate].
    Future<CodeDocument> ask(WidgetTester tester, {required bool shift}) async {
      declareOther(<LspLocation>[
        ...uses(a, named: <int>[3]),
        ...uses(b, named: <int>[5]),
      ]);
      final document = await pump(tester);
      await tester.runAsync(() => workspace.tabs.open(other));
      workspace.tabs.activate(main);
      await settle(tester);
      gate = Completer<void>();
      files.onRead = (path) => path == a ? gate.future : null;
      await caretOnOther(tester);
      await press(tester, LogicalKeyboardKey.f12, shift: shift);
      expect(find.byType(CodeReferencesDialog), findsNothing);
      return document;
    }

    final changes = <String, void Function(CodeDocument document)>{
      'an edit': (document) => document.editing.replaceSelection('x'),
      'a caret move': (document) =>
          document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 1),
      'another tab': (_) => workspace.tabs.activate(other),
    };
    for (final shift in const <bool>[false, true]) {
      final key = shift ? '⇧F12' : 'F12';
      for (final MapEntry(key: name, value: change) in changes.entries) {
        testCode('$name drops the list of $key', (tester) async {
          final document = await ask(tester, shift: shift);

          change(document);
          gate.complete();
          await settle(tester);

          expect(find.byType(CodeReferencesDialog), findsNothing);
          expect(find.text('No references'), findsNothing);
        });
      }

      testCode('going to another tab and back drops the list of $key', (tester) async {
        await ask(tester, shift: shift);

        workspace.tabs.activate(other);
        await settle(tester);
        workspace.tabs.activate(main);
        await settle(tester);
        gate.complete();
        await settle(tester);

        expect(find.byType(CodeReferencesDialog), findsNothing);
      });

      testCode('a newer jump drops the list of $key', (tester) async {
        await ask(tester, shift: shift);

        // The newer one finds nothing.
        analysis.onReferences = (path, text, position) => const <LspLocation>[];
        await press(tester, LogicalKeyboardKey.f12, shift: true);
        expect(find.text('No references'), findsOneWidget);
        gate.complete();
        await settle(tester);

        expect(find.byType(CodeReferencesDialog), findsNothing);
      });

      testCode('nothing changed: the list of $key shows', (tester) async {
        await ask(tester, shift: shift);

        gate.complete();
        await settle(tester);

        expect(find.byType(CodeReferencesDialog), findsOneWidget);
      });
    }
  });

  for (final locale in const <Locale>[Locale('en'), Locale('ru')]) {
    testCode('the grouped list of 21 files fits at 900×600 in ${locale.languageCode}', (
      tester,
    ) async {
      declareClass(<LspLocation>[
        for (var i = 0; i < 21; i++) ...uses('$root/lib/f$i.dart', created: <int>[0], named: [1]),
      ]);
      await pump(tester, size: const Size(900, 600), locale: locale);

      await openList(tester);

      final ru = locale.languageCode == 'ru';
      expect(find.text(ru ? 'Создаётся' : 'Created'), findsOneWidget);
      expect(find.text(ru ? 'Открыть первые 20' : 'Open the first 20'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.drag(rowList(), const Offset(0, -5000));
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
