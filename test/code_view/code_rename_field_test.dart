import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_hover.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_signature.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/code_view/controller/code_rename_controller.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_code_agent/code_view/widgets/code_actions_menu.dart';
import 'package:flutter_code_agent/code_view/widgets/code_completion_list.dart';
import 'package:flutter_code_agent/code_view/widgets/code_editor_view.dart';
import 'package:flutter_code_agent/code_view/widgets/code_hover_card.dart';
import 'package:flutter_code_agent/code_view/widgets/code_signature_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../support/code_rename_bench.dart';

/// F2 and its field with real keys: every key goes to whatever has the focus, typed text to
/// whatever has the text input.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const box = CodeRenameBench.box;
  const page = CodeRenameBench.page;
  const app = CodeRenameBench.app;

  /// `final value` in the file of the class.
  const valueLine = 4;
  const valueStart = 10;

  TextField fieldOf(WidgetTester tester, CodeRenameBench bench) =>
      tester.widget<TextField>(find.descendant(of: bench.field, matching: find.byType(TextField)));

  Rect textOf(WidgetTester tester, CodeRenameBench bench) =>
      tester.getRect(find.descendant(of: bench.field, matching: find.byType(EditableText)));

  /// Nothing changed, the field is gone and typing goes into the code.
  Future<void> expectBackInCode(WidgetTester tester, CodeRenameBench bench) async {
    await bench.settle(tester);
    expect(bench.field, findsNothing);
    expect(bench.list, findsNothing);
    expect(bench.textOf(box), CodeRenameBench.boxText);
    expect(bench.files.writes, isEmpty);
    expect(bench.codeHasFocus, isTrue);
    await typeText(tester, 'x');
    expect(bench.textOf(box), isNot(CodeRenameBench.boxText));
    bench.tab(box).editing.undo();
  }

  group('F2 opens', () {
    testRename('a field over the name, with the old name selected', (tester, bench) async {
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      expect(await bench.pressRename(tester), isTrue);

      final field = fieldOf(tester, bench);
      expect(field.controller!.text, 'value');
      expect(field.controller!.selection, const TextSelection(baseOffset: 0, extentOffset: 5));
      expect(field.focusNode!.hasPrimaryFocus, isTrue);
      expect(tester.getSize(bench.field).width, 160);
      final name = bench.placeOf(tester, valueLine, valueStart);
      final text = textOf(tester, bench);
      expect(text.left, moreOrLessEquals(name.dx, epsilon: 1));
      expect(text.top, moreOrLessEquals(name.dy, epsilon: 1));
      expect(text.height, moreOrLessEquals(codeCharacter.height, epsilon: 1));
      expect(bench.textOf(box), CodeRenameBench.boxText);
    });

    testRename('on a use of the name, and with the caret right behind it', (tester, bench) async {
      await bench.pump(tester);
      bench.tab(box).editing.selection = const CodeLineSelection.collapsed(index: 5, offset: 16);
      await tester.pump();
      await bench.pressRename(tester);
      expect(fieldOf(tester, bench).controller!.text, 'value');
      expect(
        textOf(tester, bench).left,
        moreOrLessEquals(bench.placeOf(tester, 5, 11).dx, epsilon: 1),
      );
    });

    testRename('a field that grows with the name', (tester, bench) async {
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await bench.pressRename(tester);
      final left = tester.getTopLeft(bench.field).dx;
      await typeText(tester, 'n' * 40);
      expect(tester.getSize(bench.field).width, greaterThan(40 * codeCharacter.width));
      expect(tester.getTopLeft(bench.field).dx, left);
    });

    testRename('at a caret that is out of view: the editor scrolls there first', (
      tester,
      bench,
    ) async {
      await bench.pump(tester, open: <String>['/p/lib/long.dart']);
      await bench.caretOn(tester, 'value');
      final scroll = bench.workspace.viewOf(bench.workspace.tabs.active!).scroll.verticalScroller
        ..jumpTo(2000);
      await tester.pump();
      await bench.pressRename(tester);
      expect(scroll.offset, lessThan(100));
      expect(bench.field, findsOneWidget);
    }, files: <String, String>{'/p/lib/long.dart': 'int value = 1;\n${'\n' * 300}// end\n'});

    testRename('over the class for a constructor without a name, and scrolls to it', (
      tester,
      bench,
    ) async {
      const long = '/p/lib/long.dart';
      final text = 'class Long {\n${'  // text\n' * 200}  Long();\n}\n';
      bench.files.put(long, text, notify: false);
      const constructor = LspRange(
        start: LspPosition(line: 201, character: 2),
        end: LspPosition(line: 201, character: 6),
      );
      const name = LspRange(
        start: LspPosition(line: 0, character: 6),
        end: LspPosition(line: 0, character: 10),
      );
      bench.analysis
        ..onPrepareRename = ((path, text, position) =>
            (target: (range: constructor, name: ''), message: null))
        ..onDocumentSymbols = (path, text) => const <DartSymbol>[
          DartSymbol(
            name: 'Long',
            kind: DartSymbolKind.classLike,
            range: LspRange(
              start: LspPosition(line: 0, character: 0),
              end: LspPosition(line: 202, character: 1),
            ),
            selectionRange: name,
          ),
        ];
      await bench.pump(tester, open: <String>[long]);
      final document = bench.tab(long);
      document.editing.selection = const CodeLineSelection.collapsed(index: 201, offset: 4);
      await tester.pump();
      await bench.pressRename(tester);

      final scroll = bench.workspace.viewOf(document).scroll.verticalScroller;
      expect(scroll.offset, 0);
      expect(fieldOf(tester, bench).controller!.text, 'Long');
      expect(
        textOf(tester, bench).topLeft,
        offsetMoreOrLessEquals(bench.placeOf(tester, 0, 6), epsilon: 1),
      );
      await pressKey(tester, LogicalKeyboardKey.escape);
      expect(document.editing.selection.extentIndex, 201);
      expect(bench.codeHasFocus, isTrue);
    });

    testRename('inside the window at its edges', (tester, bench) async {
      final text = '${'\n' * 40}${' ' * 60}final edge = 1;\n';
      bench.files.put('/p/lib/edge.dart', text, notify: false);
      await bench.pump(tester, open: <String>['/p/lib/edge.dart'], size: const Size(590, 300));
      bench.analysis.onRename = (path, text, position, name) =>
          (edit: null, message: 'A long reason. ' * 12);
      await bench.caretOn(tester, 'edge');
      await bench.pressRename(tester);
      await typeText(tester, 'n' * 90);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await bench.settle(tester);

      const window = Rect.fromLTWH(0, 0, 590, 300);
      expect(find.textContaining('A long reason.'), findsOneWidget);
      expect(window.expandToInclude(tester.getRect(bench.field)), window);
      expect(tester.takeException(), isNull);
    });

    testRename('from the find field too', (tester, bench) async {
      await bench.pump(tester);
      await pressKey(tester, LogicalKeyboardKey.keyF, meta: true);
      await tester.pump();
      expect(bench.codeHasFocus, isFalse);
      await bench.caretOn(tester, 'value');
      await bench.pressRename(tester);
      expect(bench.field, findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.escape);
      expect(bench.codeHasFocus, isTrue);
    });

    testRename('in place of the list, the hints, the hover card and the ⌘. menu', (
      tester,
      bench,
    ) async {
      bench.analysis
        ..onComplete = ((path, text, position) => <DartCompletion>[
          const DartCompletion(label: 'value', kind: DartCompletionKind.field, insertText: 'value'),
        ])
        ..onSignature = ((path, text, position) => const DartSignature(label: 'f(int a)'))
        ..onHover = ((path, text, position) => const DartHover(markdown: 'A value'))
        ..onCodeActions = (path, text, range, fixesOnly) => const <DartCodeAction>[
          DartCodeAction(
            title: 'Organize Imports',
            group: DartActionGroup.file,
            command: DartActionCommand('dart.edit.organizeImports', <Object?>[box]),
          ),
        ];
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      final name = bench.placeOf(tester, valueLine, valueStart) + const Offset(2, 5);
      await mouse.addPointer(location: name);
      await mouse.moveTo(name + const Offset(2, 1));
      await tester.pump(const Duration(seconds: 1));
      await bench.settle(tester);
      expect(find.byType(CodeHoverCard), findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.space, control: true);
      await bench.settle(tester);
      expect(find.byType(CodeCompletionList), findsOneWidget);
      await bench.pressRename(tester);
      expect(bench.field, findsOneWidget);
      expect(find.byType(CodeHoverCard), findsNothing);
      expect(find.byType(CodeCompletionList), findsNothing);

      // A pointer that rests on a name opens no card beside the field.
      await mouse.moveTo(name + const Offset(4, 2));
      await tester.pump(const Duration(seconds: 1));
      await bench.settle(tester);
      expect(find.byType(CodeHoverCard), findsNothing);
      expect(bench.field, findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.escape);
      await mouse.moveTo(Offset.zero);

      await pressKey(tester, LogicalKeyboardKey.space, meta: true, shift: true);
      await bench.settle(tester);
      expect(find.byType(CodeSignatureCard), findsOneWidget);
      await bench.pressRename(tester);
      expect(bench.field, findsOneWidget);
      expect(find.byType(CodeSignatureCard), findsNothing);
      await pressKey(tester, LogicalKeyboardKey.escape);

      await pressKey(tester, LogicalKeyboardKey.period, meta: true);
      await bench.settle(tester);
      expect(find.byType(CodeActionsMenu), findsOneWidget);
      await bench.pressRename(tester);
      expect(find.byType(CodeActionsMenu), findsNothing);
      expect(bench.field, findsOneWidget);
      expect(fieldOf(tester, bench).focusNode!.hasPrimaryFocus, isTrue);
    });

    testRename('and drops what ⌘. asked for; ⌘. drops what F2 asked for', (tester, bench) async {
      final actions = Completer<List<DartCodeAction>?>();
      final start = Completer<DartRenameStart?>();
      bench.analysis.onCodeActions = (path, text, range, fixesOnly) => actions.future;
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await pressKey(tester, LogicalKeyboardKey.period, meta: true);
      await bench.pressRename(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CodeActionsMenu), findsNothing);
      expect(bench.field, findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.escape);

      bench.analysis.onPrepareRename = (path, text, position) => start.future;
      await bench.pressRename(tester);
      await pressKey(tester, LogicalKeyboardKey.period, meta: true);
      start.complete((
        target: (
          range: const LspRange(
            start: LspPosition(line: valueLine, character: valueStart),
            end: LspPosition(line: valueLine, character: valueStart + 5),
          ),
          name: 'value',
        ),
        message: null,
      ));
      await bench.settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(bench.field, findsNothing);
      expect(find.byType(CodeActionsMenu), findsOneWidget);
      actions.complete(null);
      await bench.settle(tester);
    });
  });

  group('no field, but the reason:', () {
    /// F2 on `value`, then [message] and nothing else; the message goes after two seconds.
    Future<void> expectMessage(WidgetTester tester, CodeRenameBench bench, String message) async {
      expect(await bench.pressRename(tester), isTrue);
      expect(bench.field, findsNothing);
      expect(find.text(message), findsOneWidget);
      await tester.pump(CodeEditorView.messageDuration);
      expect(find.text(message), findsNothing);
    }

    testRename('no name at the caret', (tester, bench) async {
      await bench.pump(tester);
      bench.tab(box).editing.selection = const CodeLineSelection.collapsed(index: 2, offset: 0);
      await expectMessage(tester, bench, 'Nothing to rename here');
    });

    testRename("the server's own for a name of Flutter", (tester, bench) async {
      bench.analysis.onPrepareRename = (path, text, position) =>
          (target: null, message: "Can't be renamed: it is in the SDK.");
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await expectMessage(tester, bench, "Can't be renamed: it is in the SDK.");
    });

    testRename('a name from a generated file, in Russian too', (tester, bench) async {
      await bench.pump(tester, open: <String>[app], locale: const Locale('ru'));
      bench.analysis.onDefinition = (path, text, position) => const <LspLocation>[
        LspLocation(
          path: '/p/lib/a.g.dart',
          range: LspRange(
            start: LspPosition(line: 0, character: 0),
            end: LspPosition(line: 0, character: 1),
          ),
        ),
      ];
      await bench.caretOn(tester, 'it');
      await expectMessage(tester, bench, 'Это имя из сгенерированного файла');
    });

    testRename('a read-only file', (tester, bench) async {
      await bench.pump(tester, open: <String>['/sdk/lib/row.dart']);
      await bench.caretOn(tester, 'Row');
      await expectMessage(tester, bench, 'Read-only');
    }, files: <String, String>{'/sdk/lib/row.dart': 'class Row {}\n'});

    for (final (status, message) in const <(DartAnalysisStatus, String)>[
      (DartAnalysisStatus.starting(), 'Analyzing…'),
      (DartAnalysisStatus.unavailable(reason: 'x'), 'Dart analysis unavailable'),
    ]) {
      testRename('$status', (tester, bench) async {
        bench.analysis
          ..onPrepareRename = null
          ..status.value = status;
        await bench.pump(tester);
        await bench.caretOn(tester, 'value');
        expect(await bench.pressRename(tester), isTrue);
        expect(bench.field, findsNothing);
        // The footer says it as well.
        expect(
          find.descendant(of: find.byType(CodeEditorView), matching: find.text(message)),
          findsOneWidget,
        );
        await tester.pump(CodeEditorView.messageDuration);
      });
    }

    testRename('a request that failed', (tester, bench) async {
      bench.analysis.onPrepareRename = (path, text, position) => null;
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await expectMessage(tester, bench, 'The search did not finish');
    });
  });

  testRename('pubspec.yaml does not take F2', (tester, bench) async {
    await bench.pump(tester, open: <String>['/p/pubspec.yaml']);
    expect(await bench.pressRename(tester), isFalse);
    expect(bench.field, findsNothing);
    expect(find.text('Nothing to rename here'), findsNothing);
  }, files: <String, String>{'/p/pubspec.yaml': 'name: p\n'});

  group('nothing changes and typing goes into the code after', () {
    final ways = <String, Future<void> Function(WidgetTester tester, CodeRenameBench bench)>{
      'Esc': (tester, bench) => pressKey(tester, LogicalKeyboardKey.escape),
      'a tap outside the editor': (tester, bench) =>
          tester.tap(find.text('blank'), kind: PointerDeviceKind.mouse),
      'a tap in the code': (tester, bench) =>
          tester.tapAt(bench.placeOf(tester, 0, 3), kind: PointerDeviceKind.mouse),
      'the wheel over the code': (tester, bench) async {
        final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(bench.placeOf(tester, 8, 3));
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
      },
    };
    for (final MapEntry(key: name, value: act) in ways.entries) {
      testRename(name, (tester, bench) async {
        // Long enough to scroll.
        await bench.pump(tester, size: const Size(1280, 200));
        await bench.caretOn(tester, 'size');
        await bench.pressRename(tester);
        await typeText(tester, 'width');
        await act(tester, bench);
        await expectBackInCode(tester, bench);
        expect(bench.asked, isEmpty);
      });

      testRename('$name during the search', (tester, bench) async {
        bench.searching = Completer<void>();
        await bench.pump(tester, size: const Size(1280, 200));
        await bench.caretOn(tester, 'size');
        await bench.pressRename(tester);
        await typeText(tester, 'width');
        await pressKey(tester, LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Searching…'), findsOneWidget);
        await act(tester, bench);
        await bench.settle(tester);
        bench.searching!.complete();
        await expectBackInCode(tester, bench);
        expect(bench.asked, <String>['width']);
      });
    }

    testRename('Enter with the old name', (tester, bench) async {
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await bench.pressRename(tester);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await expectBackInCode(tester, bench);
      expect(bench.asked, isEmpty);
    });

    testRename('Esc before the field is there', (tester, bench) async {
      final start = Completer<DartRenameStart?>();
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      bench.analysis.onPrepareRename = (path, text, position) => start.future;
      await bench.pressRename(tester);
      expect(await pressKey(tester, LogicalKeyboardKey.escape), isTrue);
      start.complete((
        target: (
          range: const LspRange(
            start: LspPosition(line: valueLine, character: valueStart),
            end: LspPosition(line: valueLine, character: valueStart + 5),
          ),
          name: 'value',
        ),
        message: null,
      ));
      await expectBackInCode(tester, bench);
    });
  });

  testRename('"Searching…" at the bottom when the field takes longer than 300 ms, until Esc', (
    tester,
    bench,
  ) async {
    final start = Completer<DartRenameStart?>();
    await bench.pump(tester);
    await bench.caretOn(tester, 'value');
    bench.analysis.onPrepareRename = (path, text, position) => start.future;
    await bench.pressRename(tester);
    expect(find.text('Searching…'), findsNothing);
    await tester.pump(CodeRenameController.searchingAfter);
    expect(find.text('Searching…'), findsOneWidget);
    expect(await pressKey(tester, LogicalKeyboardKey.escape), isTrue);
    expect(find.text('Searching…'), findsNothing);
    // The answer is still on its way, but nobody waits for it.
    expect(await pressKey(tester, LogicalKeyboardKey.escape), isFalse);
    start.complete(null);
    await expectBackInCode(tester, bench);
  });

  group('while the field is open', () {
    testRename('"Searching…" after 300 ms, not before', (tester, bench) async {
      bench.searching = Completer<void>();
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await bench.pressRename(tester);
      await typeText(tester, 'area');
      await pressKey(tester, LogicalKeyboardKey.enter);
      await tester.pump(CodeRenameController.searchingAfter - const Duration(milliseconds: 10));
      expect(find.text('Searching…'), findsNothing);
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.descendant(of: bench.field, matching: find.text('Searching…')), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Searching…')).dy,
        greaterThan(textOf(tester, bench).bottom),
      );

      bench.searching!.complete();
      await bench.settle(tester);
      expect(bench.field, findsNothing);
      expect(bench.textOf(box), CodeRenameBench.boxText.replaceAll('value', 'area'));
    });

    testRename('a name that cannot be used stays, with the reason below it', (tester, bench) async {
      await bench.pump(tester);
      await bench.rename(tester, 'value', 'two words');
      const reason = "The name 'two words' can't be used.";
      expect(find.descendant(of: bench.field, matching: find.text(reason)), findsOneWidget);
      expect(tester.getTopLeft(find.text(reason)).dy, greaterThan(textOf(tester, bench).bottom));
      expect(fieldOf(tester, bench).controller!.text, 'two words');
      expect(fieldOf(tester, bench).focusNode!.hasPrimaryFocus, isTrue);
      expect(bench.textOf(box), CodeRenameBench.boxText);

      await pressKey(tester, LogicalKeyboardKey.keyA, meta: true);
      await typeText(tester, 'area');
      await pressKey(tester, LogicalKeyboardKey.enter);
      await bench.settle(tester);
      expect(bench.field, findsNothing);
      expect(bench.textOf(box), CodeRenameBench.boxText.replaceAll('value', 'area'));
    });

    testRename('a search that fails says so in the code', (tester, bench) async {
      bench.analysis.onRename = (path, text, position, name) => null;
      await bench.pump(tester);
      await bench.rename(tester, 'value', 'area');
      expect(bench.field, findsNothing);
      expect(find.text('The search did not finish'), findsOneWidget);
      expect(bench.codeHasFocus, isTrue);
      await tester.pump(CodeEditorView.messageDuration);
    });

    testRename('the keys belong to the input method while it composes a word', (
      tester,
      bench,
    ) async {
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await bench.pressRename(tester);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'w',
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange(start: 0, end: 1),
        ),
      );
      await tester.pump();
      expect(await pressKey(tester, LogicalKeyboardKey.enter), isFalse);
      expect(await pressKey(tester, LogicalKeyboardKey.escape), isFalse);
      expect(bench.field, findsOneWidget);
      expect(bench.asked, isEmpty);
    });

    testRename('the keys of the code do nothing', (tester, bench) async {
      var others = 0;
      bench.analysis
        ..onReferences = ((path, text, position) {
          others++;
          return const <LspLocation>[];
        })
        ..onCodeActions = ((path, text, range, fixesOnly) {
          others++;
          return const <DartCodeAction>[];
        })
        ..onComplete = (path, text, position) {
          others++;
          return const <DartCompletion>[];
        };
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await bench.pressRename(tester);
      await typeText(tester, 'area');
      expect(await pressKey(tester, LogicalKeyboardKey.f2), isTrue);
      expect(await pressKey(tester, LogicalKeyboardKey.period, meta: true), isTrue);
      expect(await pressKey(tester, LogicalKeyboardKey.tab), isTrue);
      await pressKey(tester, LogicalKeyboardKey.f12, shift: true);
      await pressKey(tester, LogicalKeyboardKey.space, control: true);
      await bench.settle(tester);
      expect(others, 0);
      expect(fieldOf(tester, bench).controller!.text, 'area');
      expect(fieldOf(tester, bench).focusNode!.hasPrimaryFocus, isTrue);
      expect(bench.textOf(box), CodeRenameBench.boxText);
    });

    testRename('the focus that goes to the chat closes it and stays there', (tester, bench) async {
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await bench.pressRename(tester);
      await tester.tap(find.byKey(const ValueKey<String>('chat')), kind: PointerDeviceKind.mouse);
      await bench.settle(tester);
      expect(bench.field, findsNothing);
      expect(bench.chat.hasPrimaryFocus, isTrue);
    });

    testRename('it stays when the window loses the focus', (tester, bench) async {
      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await bench.pressRename(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await bench.settle(tester);
      expect(bench.field, findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await bench.settle(tester);
      expect(fieldOf(tester, bench).focusNode!.hasPrimaryFocus, isTrue);
    });

    testRename('another page or tab closes it', (tester, bench) async {
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await bench.pressRename(tester);
      bench.covered.value = true;
      await bench.settle(tester);
      expect(bench.field, findsNothing);
      bench.covered.value = false;
      await bench.settle(tester);

      await bench.show(tester, box);
      await bench.pressRename(tester);
      expect(bench.field, findsOneWidget);
      bench.workspace.tabs.activate(page);
      await bench.settle(tester);
      expect(bench.field, findsNothing);
      expect(bench.textOf(box), CodeRenameBench.boxText);
    });
  });
}
