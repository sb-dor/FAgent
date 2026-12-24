import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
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

/// A click, F12 and ⇧F12 whose answer takes long, does not come, or comes too late.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const root = '/p';
  const main = '$root/lib/main.dart';
  const other = '$root/lib/other.dart';
  const unopened = '$root/lib/unopened.dart';
  const searching = 'Searching…';
  const failed = 'The search did not finish';
  late MemoryCodeFilesRepository files;
  late MemoryDartAnalysisRepository analysis;
  late CodeWorkspace workspace;

  /// The answer of the server to the references of `other`, a declaration on line 1 of [main].
  late Completer<List<LspLocation>?> answer;

  /// Whether another page covers the code, as Settings does.
  late ValueNotifier<bool> covered;

  /// The composer beside the code.
  late FocusNode chat;

  LspLocation at(String path, int line, int start, int end) => LspLocation(
    path: path,
    range: LspRange(
      start: LspPosition(line: line, character: start),
      end: LspPosition(line: line, character: end),
    ),
  );
  final declaration = at(main, 1, 2, 7);
  final one = <LspLocation>[declaration, at(other, 0, 5, 10)];
  final two = <LspLocation>[...one, at(other, 1, 0, 5)];

  setUp(() {
    files = MemoryCodeFilesRepository(
      files: <String, String>{
        main: 'void main() {\n  other();\n}\n',
        other: 'void other() {}\nother();\n',
        unopened: 'other();\n',
      },
    );
    answer = Completer<List<LspLocation>?>();
    analysis = MemoryDartAnalysisRepository()
      ..onDefinition = ((path, text, position) => <LspLocation>[declaration])
      ..onReferences = (path, text, position) => answer.future;
    covered = ValueNotifier<bool>(false);
    addTearDown(covered.dispose);
    chat = FocusNode();
    addTearDown(chat.dispose);
  });

  /// Lets answers and reads arrive; takes 60 ms of the test's clock.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<CodeDocument> pump(WidgetTester tester, {Locale locale = const Locale('en')}) async {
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
        ValueListenableBuilder<bool>(
          valueListenable: covered,
          builder: (context, covered, child) => Stack(
            children: <Widget>[
              // As the workspace hides the chat and the code.
              Offstage(
                offstage: covered,
                child: TickerMode(
                  enabled: !covered,
                  child: ExcludeFocus(excluding: covered, child: child!),
                ),
              ),
              if (covered) const Center(child: Text('Settings')),
            ],
          ),
          child: Row(
            children: <Widget>[
              SizedBox(width: 200, child: TextField(focusNode: chat)),
              Expanded(
                child: CodeView(workspace: workspace, onOpenExternally: (_) {}),
              ),
            ],
          ),
        ),
        locale: locale,
      ),
    );
    await tester.runAsync(() => workspace.tabs.open(other));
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

  /// ⌘-click (with [shift] ⇧⌘-click) on `other`.
  Future<void> click(WidgetTester tester, {bool shift = false}) async {
    final painter = TextPainter(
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
    final place = Offset(
      tester.getTopRight(find.byType(DefaultCodeChunkIndicator)).dx +
          CodeEditorView.padding +
          4.5 * painter.width,
      tester.getTopLeft(find.byType(CodeEditor)).dy + CodeEditorView.padding + 1.5 * painter.height,
    );
    painter.dispose();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    final gesture = await tester.startGesture(place, kind: PointerDeviceKind.mouse);
    await gesture.up();
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await tester.pump();
  }

  Future<void> key(WidgetTester tester, {bool shift = false}) async {
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();
    workspace.tabs.active!.editing.selection = const CodeLineSelection.collapsed(
      index: 1,
      offset: 3,
    );
    await tester.pump();
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pump();
  }

  final jumps = <String, Future<void> Function(WidgetTester tester)>{
    'a click': click,
    'F12': key,
    '⇧F12': (tester) => key(tester, shift: true),
  };

  for (final MapEntry(key: name, value: jump) in jumps.entries) {
    testCode('$name says that it searches from 300 ms on until the answer', (tester) async {
      await pump(tester);

      await jump(tester);
      await tester.pump(const Duration(milliseconds: 290));
      expect(find.text(searching), findsNothing);
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text(searching), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text(searching), findsOneWidget);

      answer.complete(two);
      await settle(tester);
      expect(find.text(searching), findsNothing);
      expect(find.byType(CodeReferencesDialog), findsOneWidget);
    });

    testCode('$name that failed says so, and not that there is nothing', (tester) async {
      await pump(tester);
      await jump(tester);
      await tester.pump(const Duration(milliseconds: 310));

      answer.complete(null);
      await settle(tester);

      expect(find.text(searching), findsNothing);
      expect(find.text('No references'), findsNothing);
      expect(find.text(failed), findsOneWidget);
      await tester.pump(CodeEditorView.messageDuration);
      expect(find.text(failed), findsNothing);
    });
  }

  testCode('a definition or a type that did not come says so', (tester) async {
    analysis
      ..onDefinition = ((path, text, position) => null)
      ..onTypeDefinition = (path, text, position) => null;
    await pump(tester);

    for (final shift in const <bool>[false, true]) {
      await click(tester, shift: shift);
      await settle(tester);
      expect(find.text(failed), findsOneWidget);
      await tester.pump(CodeEditorView.messageDuration);
      expect(find.text(failed), findsNothing);
    }
  });

  testCode('a quick answer shows no search', (tester) async {
    await pump(tester);
    await click(tester);
    await tester.pump(const Duration(milliseconds: 200));

    answer.complete(<LspLocation>[declaration]);
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text(searching), findsNothing);
    expect(find.text('No references'), findsOneWidget);
  });

  testCode('the message of the jump before does not end the search', (tester) async {
    await pump(tester);
    final slow = answer.future;
    analysis.onReferences = (path, text, position) => <LspLocation>[declaration];
    await click(tester);
    await settle(tester);
    expect(find.text('No references'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    analysis.onReferences = (path, text, position) => slow;
    await click(tester);
    await tester.pump();
    expect(find.text('No references'), findsNothing);
    await tester.pump(const Duration(milliseconds: 310));
    expect(find.text(searching), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(searching), findsOneWidget);
  });

  testCode('the messages are in Russian too', (tester) async {
    await pump(tester, locale: const Locale('ru'));
    await click(tester);
    await tester.pump(const Duration(milliseconds: 310));
    expect(find.text('Поиск…'), findsOneWidget);

    answer.complete(null);
    await settle(tester);
    expect(find.text('Поиск не завершён'), findsOneWidget);
  });

  /// What drops a search, and leaves the code as it was unless it says otherwise.
  final drops = <String, Future<void> Function(WidgetTester tester, CodeDocument document)>{
    'an edit': (tester, document) async => document.editing.replaceSelection('x'),
    'a caret move': (tester, document) async =>
        document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 1),
    'a caret move and back': (tester, document) async {
      final selection = document.editing.selection;
      document.editing
        ..selection = const CodeLineSelection.collapsed(index: 0, offset: 1)
        ..selection = selection;
    },
    'another tab': (tester, document) async => workspace.tabs.activate(other),
    'another tab and back': (tester, document) async {
      workspace.tabs.activate(other);
      await settle(tester);
      workspace.tabs.activate(main);
    },
    'the focus in the chat': (tester, document) async => chat.requestFocus(),
    'the focus in the chat and back': (tester, document) async {
      chat.requestFocus();
      await tester.pump();
      workspace.focusEditor();
    },
    'Settings over the code': (tester, document) async => covered.value = true,
    'Settings and back': (tester, document) async {
      covered.value = true;
      await tester.pump();
      covered.value = false;
    },
    'the focus in the chat while the window was inactive': (tester, document) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      chat.requestFocus();
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    },
  };
  for (final MapEntry(key: name, value: drop) in drops.entries) {
    for (final (what, locations) in <(String, List<LspLocation>)>[
      ('the list', two),
      ('the file', one),
    ]) {
      testCode('$name ends the search: $what does not open', (tester) async {
        addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
        final document = await pump(tester);
        await click(tester);
        await tester.pump(const Duration(milliseconds: 310));
        expect(find.text(searching), findsOneWidget);

        await drop(tester, document);
        await settle(tester);
        expect(find.text(searching, skipOffstage: false), findsNothing);
        final shown = workspace.tabs.active;
        final focus = FocusManager.instance.primaryFocus;

        answer.complete(locations);
        await settle(tester);
        await tester.pump(const Duration(seconds: 1));

        expect(find.byType(CodeReferencesDialog, skipOffstage: false), findsNothing);
        expect(workspace.tabs.active, same(shown));
        expect(workspace.history.canGoBack, isFalse);
        expect(FocusManager.instance.primaryFocus, same(focus));
        expect(find.text(searching, skipOffstage: false), findsNothing);
        expect(find.text('No references', skipOffstage: false), findsNothing);
      });
    }
  }

  testCode('Settings opened before 300 ms: the search never shows', (tester) async {
    await pump(tester);
    await click(tester);

    covered.value = true;
    await tester.pump(const Duration(milliseconds: 310));

    expect(find.text(searching, skipOffstage: false), findsNothing);
  });

  testCode('the focus leaves the editor while the rows are read: no list', (tester) async {
    final gate = Completer<void>();
    await pump(tester);
    files.onRead = (path) => path == unopened ? gate.future : null;
    await click(tester);
    await tester.pump(const Duration(milliseconds: 100));
    answer.complete(<LspLocation>[...two, at(unopened, 0, 0, 5)]);
    await settle(tester);
    expect(find.byType(CodeReferencesDialog), findsNothing);

    chat.requestFocus();
    await tester.pump();
    gate.complete();
    await settle(tester);

    expect(find.byType(CodeReferencesDialog), findsNothing);
    expect(chat.hasFocus, isTrue);
  });

  testCode('a click that takes the focus from the chat opens its list', (tester) async {
    await pump(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(chat.hasFocus, isTrue);

    await click(tester);
    await tester.pump(const Duration(milliseconds: 310));
    expect(find.text(searching), findsOneWidget);
    answer.complete(two);
    await settle(tester);

    expect(find.byType(CodeReferencesDialog), findsOneWidget);
  });

  testCode('a newer click takes the search over', (tester) async {
    await pump(tester);
    await click(tester);
    await tester.pump(const Duration(milliseconds: 310));
    expect(find.text(searching), findsOneWidget);
    final newer = Completer<List<LspLocation>?>();
    analysis.onReferences = (path, text, position) => newer.future;

    await click(tester);
    await tester.pump();
    expect(find.text(searching), findsNothing);
    await tester.pump(const Duration(milliseconds: 310));
    expect(find.text(searching), findsOneWidget);
    // The older one says nothing any more.
    answer.complete(null);
    await settle(tester);
    expect(find.text(searching), findsOneWidget);
    expect(find.text(failed), findsNothing);

    newer.complete(one);
    await settle(tester);
    expect(find.text(searching), findsNothing);
    expect(workspace.tabs.active?.path, other);
  });

  testCode('the window losing the focus does not end the search', (tester) async {
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    await pump(tester);
    await click(tester);
    await tester.pump(const Duration(milliseconds: 310));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.pump();
    expect(find.text(searching), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(find.text(searching), findsOneWidget);

    answer.complete(two);
    await settle(tester);
    expect(find.byType(CodeReferencesDialog), findsOneWidget);
  });

  testCode('an answer while the window has no focus opens its list', (tester) async {
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    await pump(tester);
    await click(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();

    answer.complete(two);
    await settle(tester);

    expect(find.byType(CodeReferencesDialog), findsOneWidget);
  });
}
