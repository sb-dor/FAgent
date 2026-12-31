import 'dart:async';
import 'dart:io' as io;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/models/rename_message.dart';
import 'package:flutter_code_agent/code_view/widgets/code_editor_view.dart';
import 'package:flutter_code_agent/code_view/widgets/code_message.dart';
import 'package:flutter_code_agent/code_view/widgets/code_rename_notice.dart';
import 'package:flutter_code_agent/code_view/widgets/code_tab_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../support/code_rename_bench.dart';

/// A rename from F2 to ⌘Z, with real keys.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const box = CodeRenameBench.box;
  const page = CodeRenameBench.page;
  const app = CodeRenameBench.app;
  const crate = '/p/lib/crate.dart';
  const boxText = CodeRenameBench.boxText;
  const appText = CodeRenameBench.appText;
  const original = <String, String>{box: boxText, page: CodeRenameBench.pageText, app: appText};

  /// Everything as it is once `Box` is `Crate`, its file too.
  final renamed = <String, String>{
    crate: boxText.replaceAll('Box', 'Crate'),
    for (final path in const <String>[page, app])
      path: original[path]!.replaceAll('Box', 'Crate').replaceAll('box.dart', 'crate.dart'),
  };
  final undo = find.widgetWithText(TextButton, 'Undo');

  /// How long the message with "Undo" stays.
  const noticeDuration = Duration(seconds: 10);

  Future<void> pressUndo(WidgetTester tester, CodeRenameBench bench) async {
    expect(await pressKey(tester, LogicalKeyboardKey.keyZ, meta: true), isTrue);
    await bench.settle(tester);
  }

  Future<void> pressRedo(WidgetTester tester, CodeRenameBench bench) async {
    expect(await pressKey(tester, LogicalKeyboardKey.keyZ, meta: true, shift: true), isTrue);
    await bench.settle(tester);
  }

  /// Rename `twice` to `double` in the file of the class and in [app]; no file gets another name.
  Future<void> renameTwice(WidgetTester tester, CodeRenameBench bench, [String to = 'dbl']) =>
      bench.renameAll(tester, 'twice', to);

  final twice = <String, String>{
    ...original,
    box: boxText.replaceAll('twice', 'dbl'),
    app: appText.replaceAll('twice', 'dbl'),
  };

  group('a name of this file only', () {
    testRename('is changed at once, without a list or a message; ⌘Z is the editor\'s', (
      tester,
      bench,
    ) async {
      await bench.pump(tester);
      await bench.rename(tester, 'value', 'area', nth: 1);

      expect(bench.list, findsNothing);
      expect(undo, findsNothing);
      expect(find.textContaining('Renamed'), findsNothing);
      final changed = boxText.replaceAll('value', 'area');
      expect(bench.textOf(box), changed);
      expect(bench.files.files[box], changed);
      expect(bench.tab(box).unsaved, isFalse);
      expect(bench.codeHasFocus, isTrue);
      // The caret is still in the name.
      final caret = bench.tab(box).editing.selection;
      expect((caret.extentIndex, caret.extentOffset), (5, 12));

      expect(bench.workspace.changes.undoable(bench.tab(box)), isNull);
      await pressUndo(tester, bench);
      expect(bench.textOf(box), boxText);
      expect(bench.tab(box).unsaved, isTrue);
      await pressRedo(tester, bench);
      expect(bench.textOf(box), changed);
    });

    testRename('stays unsaved in a file that was', (tester, bench) async {
      await bench.pump(tester);
      await bench.caretOn(tester, 'value');
      await typeText(tester, 'x');
      await bench.rename(tester, 'vxalue', 'area');
      expect(bench.textOf(box), boxText.replaceFirst('value', 'area'));
      expect(bench.files.files[box], boxText);
      expect(bench.tab(box).unsaved, isTrue);
    });

    testRename('a file that cannot be written is named', (tester, bench) async {
      await bench.pump(tester);
      bench.files.writeError = const io.FileSystemException('No space left');
      await bench.rename(tester, 'value', 'area');
      expect(find.text('Nothing was renamed: box.dart could not be written'), findsOneWidget);
      expect(undo, findsNothing);
      expect(bench.textOf(box), boxText);
      await tester.pump(noticeDuration);
    });
  });

  group('a name of more files', () {
    testRename('is in the list; Enter renames, the message says so', (tester, bench) async {
      await bench.pump(tester);
      await bench.rename(tester, 'twice', 'dbl');
      expect(bench.list, findsOneWidget);
      expect(find.text('twice → dbl'), findsOneWidget);
      expect(find.text('2 places, 2 files'), findsOneWidget);
      // The file of the caret first.
      expect(
        tester.getTopLeft(find.text('lib/box.dart')).dy,
        lessThan(tester.getTopLeft(find.text('lib/app.dart')).dy),
      );
      expect(bench.files.files, original);

      await pressKey(tester, LogicalKeyboardKey.enter);
      await bench.settle(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(bench.list, findsNothing);
      expect(bench.files.files, twice);
      expect(bench.textOf(box), twice[box]);
      expect(find.text('Renamed: 2 places in 2 files'), findsOneWidget);
      expect(undo, findsOneWidget);
      expect(bench.codeHasFocus, isTrue);
      final caret = bench.tab(box).editing.selection;
      expect((caret.extentIndex, caret.extentOffset), (3, 7));
    });

    testRename('Esc in the list goes back to the code', (tester, bench) async {
      await bench.pump(tester);
      await bench.rename(tester, 'twice', 'dbl');
      await pressKey(tester, LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 300));
      expect(bench.list, findsNothing);
      expect(bench.files.files, original);
      expect(bench.codeHasFocus, isTrue);
      expect(find.textContaining('Renamed'), findsNothing);
      // It can be asked for again.
      await renameTwice(tester, bench);
      expect(bench.files.files, twice);
    });

    testRename('the message goes after 10 s and stays when the tab changes or closes', (
      tester,
      bench,
    ) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      bench.workspace.tabs.activate(page);
      await tester.pump(const Duration(seconds: 4));
      expect(undo, findsOneWidget);
      bench.workspace.tabs
        ..close(page)
        ..close(box);
      await tester.pump(const Duration(seconds: 4));
      expect(undo, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(undo, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1000));
      expect(undo, findsNothing);
      expect(find.textContaining('Renamed'), findsNothing);
    });

    testRename('open files with unsaved edits stay unsaved, and the message counts them', (
      tester,
      bench,
    ) async {
      await bench.pump(tester, open: <String>[app, box]);
      for (final path in const <String>[app, box]) {
        bench.tab(path).editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 0);
        bench.tab(path).editing.replaceSelection('// x\n');
      }
      await tester.pump();
      await renameTwice(tester, bench);
      expect(find.text('Renamed: 2 places in 2 files. 2 files are unsaved'), findsOneWidget);
      expect(bench.files.files, original);
      expect(bench.textOf(app), '// x\n${twice[app]}');
      expect(bench.textOf(box), '// x\n${twice[box]}');
    });

    testRename('the message in Russian', (tester, bench) async {
      await bench.pump(tester, locale: const Locale('ru'));
      bench.tab(box).editing.replaceSelection(' ');
      await tester.pump();
      await renameTwice(tester, bench);
      expect(
        find.text('Переименовано: 2 места в 2 файлах. Не сохранено файлов: 1'),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, 'Отменить'), findsOneWidget);
    });

    testRename('a warning puts the focus on "Cancel", also for one file', (tester, bench) async {
      bench.analysis.onOverridden = (path, position) => const LspLocation(
        path: '/sdk/lib/widget.dart',
        range: LspRange(
          start: LspPosition(line: 0, character: 5),
          end: LspPosition(line: 0, character: 10),
        ),
      );
      await bench.pump(tester);
      await bench.rename(tester, 'value', 'area');
      expect(
        find.text(
          'value overrides a method from outside the project. '
          'After the rename it no longer does.',
        ),
        findsOneWidget,
      );
      await pressKey(tester, LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 300));
      expect(bench.textOf(box), boxText);
      expect(bench.codeHasFocus, isTrue);

      await bench.rename(tester, 'value', 'area');
      await tester.tap(find.text('Rename'), kind: PointerDeviceKind.mouse);
      await bench.settle(tester);
      expect(bench.textOf(box), boxText.replaceAll('value', 'area'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(bench.codeHasFocus, isTrue);
      // Within one file.
      expect(undo, findsNothing);
    }, files: <String, String>{'/sdk/lib/widget.dart': 'void value() {}\n'});

    testRename('a check for overridden members that fails is told, also for one file', (
      tester,
      bench,
    ) async {
      const unknown = 'Could not check whether this overrides a member from outside the project.';
      bench.analysis.overriddenFails = true;
      await bench.pump(tester);
      await bench.rename(tester, 'value', 'area');
      expect(bench.list, findsOneWidget);
      expect(find.text(unknown), findsOneWidget);
      expect(find.textContaining('overrides a method'), findsNothing);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 300));
      expect(bench.textOf(box), boxText);

      // Asked again, it can work.
      bench.analysis.overriddenFails = false;
      await bench.rename(tester, 'value', 'area');
      expect(bench.list, findsNothing);
      expect(bench.textOf(box), boxText.replaceAll('value', 'area'));
    });

    testRename(
      'a use of `super` in a file that is not open is in the warning',
      (tester, bench) async {
        bench.analysis.onOverridden = (path, position) => const LspLocation(
          path: '/sdk/lib/widget.dart',
          range: LspRange(
            start: LspPosition(line: 0, character: 4),
            end: LspPosition(line: 0, character: 9),
          ),
        );
        await bench.pump(tester);
        await bench.rename(tester, 'twice', 'dbl');
        expect(
          find.textContaining(
            'Calls such as super.twice() become super.dbl() and may no longer compile.',
          ),
          findsOneWidget,
        );
        await pressKey(tester, LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 300));
        expect(bench.files.files[box], boxText);
      },
      files: <String, String>{
        '/sdk/lib/widget.dart': 'int twice() => 0;\n',
        '/p/lib/more.dart': 'class More extends Box {\n  int twice() => super.twice() + 1;\n}\n',
      },
    );
  });

  group('the file of the class', () {
    testRename('gets the new name in its tab; ⌘Z and ⇧⌘Z take it along', (tester, bench) async {
      await bench.pump(tester, open: <String>[box, page]);
      await bench.show(tester, box);
      await bench.renameAll(tester, 'Box', 'Crate');
      expect(bench.files.files, renamed);
      expect(bench.workspace.tabs.tabs.map((tab) => tab.path), <String>[crate, page]);
      expect(bench.workspace.tabs.active!.path, crate);
      expect(find.text('Renamed: 4 places in 3 files'), findsOneWidget);
      expect(bench.codeHasFocus, isTrue);

      await pressUndo(tester, bench);
      expect(bench.files.files, original);
      expect(bench.workspace.tabs.active!.path, box);
      expect(undo, findsNothing);
      expect(bench.codeHasFocus, isTrue);

      await pressRedo(tester, bench);
      expect(bench.files.files, renamed);
      expect(bench.codeHasFocus, isTrue);
      await pressUndo(tester, bench);
      expect(bench.files.files, original);
    });

    testRename('keeps its name with the box cleared', (tester, bench) async {
      await bench.pump(tester);
      await bench.rename(tester, 'Box', 'Crate');
      await tester.tap(find.byType(Checkbox), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await pressKey(tester, LogicalKeyboardKey.enter);
      await bench.settle(tester);
      expect(bench.files.files.keys, original.keys);
      expect(bench.files.files[page], contains("'box.dart'"));
      expect(bench.files.files[page], contains('Crate make()'));
    });

    testRename('keeps its name when there is a file of that name', (tester, bench) async {
      await bench.pump(tester);
      await bench.rename(tester, 'Box', 'Crate');
      expect(find.text('crate.dart already exists: the file keeps its name'), findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await bench.settle(tester);
      expect(bench.files.files[crate], '// taken\n');
      expect(bench.files.files[box], renamed[crate]);
    }, files: <String, String>{crate: '// taken\n'});

    testRename('a file of the new name that appears under the list: nothing changes', (
      tester,
      bench,
    ) async {
      await bench.pump(tester);
      await bench.rename(tester, 'Box', 'Crate');
      // Before the watch hears of it.
      bench.files.put(crate, '// new\n', notify: false);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await bench.settle(tester);
      expect(find.text('The code changed meanwhile'), findsOneWidget);
      expect(bench.files.files, <String, String>{...original, crate: '// new\n'});
      await tester.pump(CodeEditorView.messageDuration);
    });
  });

  group(
    'the code changed while the list was shown: nothing is renamed, and the message says so',
    () {
      final writes = <String, void Function(CodeRenameBench bench)>{
        'one of its files, open': (bench) => bench.files.put(box, '// agent\n$boxText'),
        'one of its files, not open': (bench) => bench.files.put(app, '// agent\n$appText'),
        'before the watch hears of it': (bench) =>
            bench.files.put(app, '// agent\n$appText', notify: false),
        'another Dart file, with a new use perhaps': (bench) =>
            bench.files.put('/p/lib/new.dart', '// agent\n'),
      };
      for (final MapEntry(key: name, value: write) in writes.entries) {
        testRename(name, (tester, bench) async {
          await bench.pump(tester);
          await bench.rename(tester, 'twice', 'dbl');
          write(bench);
          await bench.settle(tester);
          final before = Map<String, String>.of(bench.files.files);
          expect(bench.list, findsOneWidget);
          await pressKey(tester, LogicalKeyboardKey.enter);
          await bench.settle(tester);
          expect(find.text('The code changed meanwhile'), findsOneWidget);
          expect(undo, findsNothing);
          expect(bench.files.files, before);
          expect(bench.files.writes, isEmpty);
          await tester.pump(const Duration(milliseconds: 300));
          expect(bench.codeHasFocus, isTrue);
          await tester.pump(CodeEditorView.messageDuration);
          expect(find.text('The code changed meanwhile'), findsNothing);
        });
      }

      testRename('a file that is not Dart does not count', (tester, bench) async {
        await bench.pump(tester);
        await bench.rename(tester, 'twice', 'dbl');
        bench.files.put('/p/notes.md', 'x');
        await bench.settle(tester);
        await pressKey(tester, LogicalKeyboardKey.enter);
        await bench.settle(tester);
        expect(bench.files.files[app], twice[app]);
      });
    },
  );

  testRename('an answer that does not fit the files says that the code changed', (
    tester,
    bench,
  ) async {
    await bench.pump(tester);
    bench.analysis.onRename = (path, text, position, name) => (
      edit: const DartProjectEdit(<String, List<LspTextEdit>>{
        box: <LspTextEdit>[
          LspTextEdit(
            range: LspRange(
              start: LspPosition(line: 0, character: 0),
              end: LspPosition(line: 0, character: 5),
            ),
            newText: 'area',
          ),
        ],
      }),
      message: null,
    );
    await bench.rename(tester, 'value', 'area');
    expect(find.text('The code changed meanwhile'), findsOneWidget);
    expect(bench.textOf(box), boxText);
    await tester.pump(CodeEditorView.messageDuration);
  });

  group('no list and no change when the user went on', () {
    /// How to go on, for a search with the field open and for one whose answer is being checked.
    final ways = <String, Future<void> Function(WidgetTester tester, CodeRenameBench bench)>{
      'to another tab': (tester, bench) async => bench.workspace.tabs.activate(page),
      'to Settings': (tester, bench) async => bench.covered.value = true,
      'to the chat alone': (tester, bench) async => bench.shown.value = false,
      'with the keyboard into the chat': (tester, bench) async => bench.chat.requestFocus(),
    };
    for (final MapEntry(key: name, value: go) in ways.entries) {
      for (final word in const <String>['twice', 'value']) {
        testRename('$name during the search for `$word`', (tester, bench) async {
          bench.searching = Completer<void>();
          await bench.pump(tester);
          await bench.rename(tester, word, 'dbl');
          await go(tester, bench);
          await tester.pump();
          bench.searching!.complete();
          await bench.settle(tester);
          expect(bench.list, findsNothing);
          expect(find.textContaining('meanwhile'), findsNothing);
          expect(bench.files.files, original);
          expect(bench.textOf(box), boxText);
        });

        testRename('$name while the answer for `$word` is checked', (tester, bench) async {
          final checked = Completer<LspLocation?>();
          bench.analysis.onOverridden = (path, position) => checked.future;
          await bench.pump(tester);
          await bench.rename(tester, word, 'dbl');
          expect(bench.field, findsNothing);
          await go(tester, bench);
          await tester.pump();
          checked.complete(null);
          await bench.settle(tester);
          expect(bench.list, findsNothing);
          expect(find.textContaining('meanwhile'), findsNothing);
          expect(bench.files.files, original);
          expect(bench.textOf(box), boxText);
        });
      }
    }

    testRename('Esc while the answer is checked', (tester, bench) async {
      final checked = Completer<LspLocation?>();
      bench.analysis.onOverridden = (path, position) => checked.future;
      await bench.pump(tester);
      await bench.rename(tester, 'twice', 'dbl');
      expect(await pressKey(tester, LogicalKeyboardKey.escape), isTrue);
      checked.complete(null);
      await bench.settle(tester);
      expect(bench.list, findsNothing);
      expect(bench.files.files, original);
    });

    testRename('but the list opens while the window has no focus', (tester, bench) async {
      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      bench.searching = Completer<void>();
      await bench.pump(tester);
      await bench.rename(tester, 'twice', 'dbl');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await bench.settle(tester);
      bench.searching!.complete();
      await bench.settle(tester);
      expect(bench.list, findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await bench.settle(tester);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await bench.settle(tester);
      expect(bench.files.files, twice);
    });
  });

  group('the focus while a file gets its new name', () {
    final composer = find.byKey(const ValueKey<String>('chat'));

    String chatText(WidgetTester tester) => tester
        .widget<EditableText>(find.descendant(of: composer, matching: find.byType(EditableText)))
        .controller
        .text;

    Future<void> clickChat(WidgetTester tester) async {
      await tester.tap(composer, kind: PointerDeviceKind.mouse);
      await tester.pump();
    }

    /// `Box` becomes `Crate`, or that is undone or made again: what is asked for [action] is done,
    /// and the writes wait for the result.
    Future<Completer<void>> begin(WidgetTester tester, CodeRenameBench bench, String action) async {
      await bench.pump(tester);
      if (action != 'rename') await bench.renameAll(tester, 'Box', 'Crate');
      if (action == 'redo') await pressUndo(tester, bench);
      final writing = Completer<void>();
      bench.files.onWrite = (path) => writing.future;
      switch (action) {
        case 'undo':
          await pressUndo(tester, bench);
        case 'redo':
          await pressRedo(tester, bench);
        default:
          await bench.renameAll(tester, 'Box', 'Crate');
      }
      expect(bench.workspace.changes.busy, isTrue);
      expect(bench.codeHasFocus, isTrue);
      return writing;
    }

    Future<void> end(WidgetTester tester, CodeRenameBench bench, Completer<void> writing) async {
      writing.complete();
      await bench.settle(tester);
      expect(bench.workspace.changes.busy, isFalse);
    }

    for (final action in const <String>['rename', 'undo', 'redo']) {
      final path = action == 'undo' ? box : crate;
      final texts = action == 'undo' ? original : renamed;

      testRename('$action: what is typed for the chat meanwhile is all there', (
        tester,
        bench,
      ) async {
        final writing = await begin(tester, bench, action);
        await clickChat(tester);
        await typeText(tester, 'hel');
        await end(tester, bench, writing);
        await typeText(tester, 'lo');

        expect(chatText(tester), 'hello');
        expect(bench.workspace.tabs.active!.path, path);
        expect(bench.textOf(path), texts[path]);
        expect(bench.files.files, texts);

        // Later the tab takes it like any other.
        bench.workspace.tabs.activate(page);
        await bench.settle(tester);
        await clickChat(tester);
        bench.workspace.tabs.activate(path);
        await bench.settle(tester);
        expect(bench.codeHasFocus, isTrue);
        await tester.pump(noticeDuration);
      });

      testRename('$action: the code keeps it, typing goes on there', (tester, bench) async {
        final writing = await begin(tester, bench, action);
        await end(tester, bench, writing);
        expect(bench.codeHasFocus, isTrue);
        await typeText(tester, 'x');
        expect(bench.textOf(path), hasLength(texts[path]!.length + 1));
        await tester.pump(noticeDuration);
      });
    }

    testRename('without a frame between Enter and the writes the code gets it', (
      tester,
      bench,
    ) async {
      await bench.pump(tester);
      await bench.rename(tester, 'Box', 'Crate');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.idle();
      expect(bench.workspace.changes.busy, isFalse);
      expect(bench.workspace.tabs.active!.path, crate);
      await bench.settle(tester);
      expect(bench.codeHasFocus, isTrue);
      await tester.pump(noticeDuration);
    });

    for (final inChat in const <bool>[false, true]) {
      testRename('${inChat ? 'the chat' : 'the code'} gets it back with the window', (
        tester,
        bench,
      ) async {
        addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
        final writing = await begin(tester, bench, 'rename');
        if (inChat) await clickChat(tester);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await bench.settle(tester);
        await end(tester, bench, writing);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await bench.settle(tester);
        expect(bench.chat.hasPrimaryFocus, inChat);
        expect(bench.codeHasFocus, !inChat);
        await tester.pump(noticeDuration);
      });
    }

    testRename('a tab opened meanwhile under the new name does not take it from the chat', (
      tester,
      bench,
    ) async {
      final writing = await begin(tester, bench, 'rename');
      await tester.runAsync(() => bench.workspace.tabs.open(crate));
      await bench.show(tester, box);
      await clickChat(tester);
      await typeText(tester, 'hel');
      await end(tester, bench, writing);
      await typeText(tester, 'lo');

      expect(bench.workspace.tabs.active!.path, crate);
      expect(chatText(tester), 'hello');
      expect(bench.textOf(crate), renamed[crate]);
      await tester.pump(noticeDuration);
    });

    testRename('a dialog opened meanwhile keeps what is typed in it', (tester, bench) async {
      final writing = await begin(tester, bench, 'rename');
      final field = TextEditingController();
      addTearDown(field.dispose);
      showDialog<void>(
        context: tester.element(find.byType(CodeEditor)),
        builder: (context) => Dialog(child: TextField(controller: field, autofocus: true)),
      ).ignore();
      await bench.settle(tester);
      await typeText(tester, 'hel');
      await end(tester, bench, writing);
      await typeText(tester, 'lo');
      expect(field.text, 'hello');
      expect(bench.textOf(crate), renamed[crate]);

      await pressKey(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.pump(noticeDuration);
    });

    testRename('renamed while the code was away: it takes it when it comes back', (
      tester,
      bench,
    ) async {
      final writing = await begin(tester, bench, 'rename');
      bench.shown.value = false;
      await bench.settle(tester);
      await end(tester, bench, writing);
      bench.shown.value = true;
      await bench.settle(tester);
      expect(bench.workspace.tabs.active!.path, crate);
      expect(bench.codeHasFocus, isTrue);
    });

    for (final (name, frame) in const <(String, bool)>[
      ('while the files are written', true),
      ('in the frame of the last write', false),
    ]) {
      testRename('another tab was chosen $name: the renamed one takes it once it is shown', (
        tester,
        bench,
      ) async {
        final writing = await begin(tester, bench, 'rename');
        await clickChat(tester);
        bench.workspace.tabs.activate(page);
        if (frame) await bench.settle(tester);
        writing.complete();
        await tester.idle();
        expect(bench.workspace.changes.busy, isFalse);
        await bench.settle(tester);
        await clickChat(tester);

        await tester.tap(
          find.descendant(of: find.byType(CodeTabBar), matching: find.text('crate.dart')),
          kind: PointerDeviceKind.mouse,
        );
        await bench.settle(tester);
        expect(bench.workspace.tabs.active!.path, crate);
        expect(bench.codeHasFocus, isTrue);
        await tester.pump(noticeDuration);
      });
    }
  });

  group('⌘Z', () {
    testRename('takes the typing back first, then the rename in every file', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await typeText(tester, 'x');
      final typed = bench.textOf(box);
      expect(typed, isNot(twice[box]));

      await pressUndo(tester, bench);
      expect(bench.textOf(box), twice[box]);
      expect(bench.files.files, twice);
      await pressUndo(tester, bench);
      expect(bench.files.files, original);
      expect(bench.textOf(box), boxText);
      expect(undo, findsNothing);

      await pressRedo(tester, bench);
      expect(bench.files.files, twice);
    });

    testRename('in another file of the rename does the same', (tester, bench) async {
      await bench.pump(tester, open: <String>[app, page, box]);
      await renameTwice(tester, bench);
      await bench.show(tester, app);
      await pressUndo(tester, bench);
      expect(bench.files.files, original);
      expect(bench.textOf(box), boxText);
    });

    testRename('in a file the rename did not touch is the editor\'s', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await bench.show(tester, page);
      await typeText(tester, 'x');
      await pressUndo(tester, bench);
      expect(bench.textOf(page), CodeRenameBench.pageText);
      await pressUndo(tester, bench);
      expect(bench.files.files, twice);
      expect(undo, findsOneWidget);
    });

    testRename('is refused when another file changed, then undoes it here only', (
      tester,
      bench,
    ) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      final changed = '// agent\n${twice[app]}';
      bench.files.put(app, changed);
      await bench.settle(tester);

      await pressUndo(tester, bench);
      expect(find.text('Not undone: app.dart changed since'), findsOneWidget);
      expect(undo, findsNothing);
      expect(bench.textOf(box), twice[box]);
      expect(bench.files.files, <String, String>{...twice, app: changed});

      await pressUndo(tester, bench);
      expect(bench.textOf(box), boxText);
      expect(bench.files.files[app], changed);
      expect(find.text('Not undone: app.dart changed since'), findsOneWidget);
      await tester.pump(noticeDuration);
      expect(find.textContaining('Not undone'), findsNothing);

      // What was undone here comes back here.
      await pressRedo(tester, bench);
      expect(bench.textOf(box), twice[box]);
    });

    testRename('is refused in Russian too', (tester, bench) async {
      await bench.pump(tester, locale: const Locale('ru'));
      await renameTwice(tester, bench);
      bench.files.put(app, '// agent');
      await bench.settle(tester);
      await pressUndo(tester, bench);
      expect(find.text('Не отменено, с тех пор есть изменения: app.dart'), findsOneWidget);
      await tester.pump(noticeDuration);
    });

    testRename(
      'names three files at most',
      (tester, bench) async {
        await bench.pump(tester);
        await renameTwice(tester, bench);
        for (var i = 0; i < 5; i++) {
          bench.files.put('/p/lib/more_$i.dart', '// agent', notify: false);
        }
        await bench.settle(tester);
        await pressUndo(tester, bench);
        expect(
          find.text('Not undone: more_0.dart, more_1.dart, more_2.dart… changed since'),
          findsOneWidget,
        );
        await tester.pump(noticeDuration);
      },
      files: <String, String>{
        for (var i = 0; i < 5; i++) '/p/lib/more_$i.dart': 'final a = Box().twice();\n',
      },
    );

    testRename('that cannot write a file says which', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      bench.files.writeError = const io.FileSystemException('No space left');
      await pressUndo(tester, bench);
      expect(find.text('Not undone: app.dart could not be written'), findsOneWidget);
      expect(bench.files.files, twice);
      expect(bench.textOf(box), twice[box]);
      await tester.pump(noticeDuration);
    });

    testRename('two renames, the newest first', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await bench.rest(tester);
      await bench.renameAll(tester, 'dbl', 'both');
      expect(bench.files.files[app], appText.replaceAll('twice', 'both'));
      await pressUndo(tester, bench);
      expect(bench.files.files, twice);
      expect(undo, findsNothing);
      await pressUndo(tester, bench);
      expect(bench.files.files, original);
    });
  });

  group('what ⌘Z and ⇧⌘Z did in other files', () {
    const undone = 'Undone in 2 files';
    const redone = 'Redone in 2 files';

    testRename('is said for 2 s, without a button', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await pressUndo(tester, bench);
      expect(find.text(undone), findsOneWidget);
      expect(find.byType(CodeMessage), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
      // The code under it takes the clicks, as with the editor's own messages.
      expect(find.text(undone).hitTestable(), findsNothing);
      await pressRedo(tester, bench);
      expect(find.text(undone), findsNothing);
      expect(find.text(redone), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1900));
      expect(find.text(redone), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(CodeMessage), findsNothing);
    });

    testRename('is not said when only the shown file changed, its name too', (tester, bench) async {
      const sole = '/p/lib/sole.dart';
      await bench.pump(tester, open: const <String>[page, sole]);
      await bench.renameAll(tester, 'Sole', 'Only');
      expect(bench.files.files.keys, contains('/p/lib/only.dart'));
      await pressUndo(tester, bench);
      expect(bench.files.files.keys, contains(sole));
      expect(find.byType(CodeMessage), findsNothing);
      await pressRedo(tester, bench);
      expect(bench.files.files.keys, contains('/p/lib/only.dart'));
      expect(find.byType(CodeMessage), findsNothing);

      // The same in one file that is not the one in front.
      await pressUndo(tester, bench);
      await bench.rest(tester);
      await bench.renameAll(tester, 'Sole', 'Only');
      await bench.show(tester, page);
      await tester.tap(undo, kind: PointerDeviceKind.mouse);
      await bench.settle(tester);
      expect(bench.files.files.keys, contains(sole));
      expect(find.text('Undone in 1 file'), findsOneWidget);
    }, files: const <String, String>{'/p/lib/sole.dart': 'class Sole {}\n'});

    testRename('is said from any tab, and without one', (tester, bench) async {
      await bench.pump(tester, open: <String>[app, page, box]);
      await renameTwice(tester, bench);
      await bench.show(tester, app);
      await pressUndo(tester, bench);
      expect(find.text(undone), findsOneWidget);
      await pressRedo(tester, bench);
      expect(find.text(redone), findsOneWidget);
      await bench.rest(tester);
      await bench.show(tester, box);
      await bench.renameAll(tester, 'dbl', 'both');
      for (final document in bench.workspace.tabs.tabs) {
        bench.workspace.tabs.close(document.path);
      }
      await bench.settle(tester);
      await tester.tap(undo, kind: PointerDeviceKind.mouse);
      await bench.settle(tester);
      expect(bench.files.files, twice);
      expect(find.text(undone), findsOneWidget);
    });

    testRename('makes way for the message of the next rename', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await pressUndo(tester, bench);
      expect(find.text(undone), findsOneWidget);
      await bench.rename(tester, 'twice', 'dbl');
      // The search waits until the files rest.
      await bench.rest(tester);
      expect(bench.list, findsOneWidget);
      expect(find.text(undone), findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await bench.settle(tester);
      expect(find.text(undone), findsNothing);
      expect(undo, findsOneWidget);
      await tester.pump(noticeDuration);
    });

    for (final isHalfway in const <bool>[false, true]) {
      testRename(
        'leaves the message that names files '
        '${isHalfway ? 'left half changed' : 'that changed since'}, and is beside it',
        (tester, bench) async {
          await bench.pump(tester);
          await bench.show(tester, page);
          await bench.renameAll(tester, 'make', 'build');
          await bench.rest(tester);
          await bench.show(tester, box);
          await renameTwice(tester, bench);
          if (isHalfway) {
            final written = <String>{};
            bench.files.onWrite = (path) {
              if (path == box || !written.add(path)) throw const io.FileSystemException('Broken');
            };
          } else {
            bench.files.put(app, '// agent\n${bench.files.files[app]}');
            await bench.settle(tester);
          }
          await pressUndo(tester, bench);
          bench.files.onWrite = null;
          final named = find.textContaining(
            isHalfway ? 'the change was undone in: lib/app.dart' : 'Not undone: app.dart',
          );
          expect(named, findsOneWidget);

          await bench.show(tester, page);
          await pressUndo(tester, bench);
          expect(bench.files.files[page], CodeRenameBench.pageText);
          expect(find.text(undone), findsOneWidget);
          expect(named, findsOneWidget);
          expect(tester.getRect(find.text(undone)).overlaps(tester.getRect(named)), isFalse);
          await tester.pump(const Duration(seconds: 2));
          expect(find.text(undone), findsNothing);
          expect(named, findsOneWidget);
          await tester.pump(noticeDuration);
        },
        files: const <String, String>{
          '/p/lib/more.dart': "import 'page.dart';\n\nfinal more = make();\n",
        },
      );
    }

    test('is counted in English and Russian', () {
      String text(String language, int files, {required bool isRedo}) => renameMessageText(
        lookupGeneratedLocalization(Locale(language)),
        RenameUndone(files: files, isRedo: isRedo),
        root: '/p',
      );
      expect(
        <String>[
          for (final files in <int>[1, 2, 5, 21]) text('ru', files, isRedo: false),
        ],
        <String>[
          'Отменено в 1 файле',
          'Отменено в 2 файлах',
          'Отменено в 5 файлах',
          'Отменено в 21 файле',
        ],
      );
      expect(
        <String>[
          for (final files in <int>[1, 2, 5, 21]) text('ru', files, isRedo: true),
        ],
        <String>[
          'Повторено в 1 файле',
          'Повторено в 2 файлах',
          'Повторено в 5 файлах',
          'Повторено в 21 файле',
        ],
      );
      expect(text('en', 1, isRedo: false), 'Undone in 1 file');
      expect(text('en', 1, isRedo: true), 'Redone in 1 file');
    });
  });

  group('a held key', () {
    /// An agent changes [app], so that nothing about it can be taken back or made again.
    Future<String> changeApp(WidgetTester tester, CodeRenameBench bench) async {
      final changed = '// agent\n${bench.files.files[app]}';
      bench.files.put(app, changed);
      await bench.settle(tester);
      return changed;
    }

    testRename('⌘Z stops at an undo that is refused, until it is pressed again', (
      tester,
      bench,
    ) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await typeText(tester, 'x');
      final changed = await changeApp(tester, bench);

      await holdKey(
        tester,
        LogicalKeyboardKey.keyZ,
        repeats: 6,
        between: () => bench.settle(tester),
      );
      expect(find.text('Not undone: app.dart changed since'), findsOneWidget);
      expect(bench.textOf(box), twice[box]);
      expect(bench.files.files[app], changed);

      await pressUndo(tester, bench);
      expect(bench.textOf(box), boxText);
      expect(bench.files.files[app], changed);
      await tester.pump(noticeDuration);
    });

    testRename('⌘ or ⇧ pressed anew with Z still down is not another ⌘Z', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await changeApp(tester, bench);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
      await bench.settle(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaRight);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyZ);
      await bench.settle(tester);
      expect(bench.textOf(box), twice[box]);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump(noticeDuration);
    });

    testRename('⌘Z whose repeats come faster than the answer', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await changeApp(tester, bench);
      await holdKey(
        tester,
        LogicalKeyboardKey.keyZ,
        repeats: 40,
        between: () => tester.pump(const Duration(milliseconds: 5)),
      );
      await bench.settle(tester);
      expect(bench.textOf(box), twice[box]);
      await tester.pump(noticeDuration);
    });

    testRename('⇧⌘Z stops at a redo that is refused, until it is pressed again', (
      tester,
      bench,
    ) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await pressUndo(tester, bench);
      final changed = await changeApp(tester, bench);

      await holdKey(
        tester,
        LogicalKeyboardKey.keyZ,
        shift: true,
        repeats: 6,
        between: () => bench.settle(tester),
      );
      expect(find.text('The code changed meanwhile'), findsOneWidget);
      expect(bench.textOf(box), boxText);
      await pressRedo(tester, bench);
      expect(bench.textOf(box), twice[box]);
      expect(bench.files.files[app], changed);
      await tester.pump(CodeEditorView.messageDuration);
    });

    testRename('⌘Z goes on after an undo that was done, as in any editor', (tester, bench) async {
      await bench.pump(tester);
      bench.tab(box).editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 0);
      await tester.pump();
      await typeText(tester, '// x\n');
      await bench.workspace.tabs.save(bench.tab(box));
      await bench.rest(tester);
      await renameTwice(tester, bench);
      await holdKey(
        tester,
        LogicalKeyboardKey.keyZ,
        repeats: 6,
        between: () => bench.settle(tester),
      );
      expect(bench.files.files[app], appText);
      expect(bench.textOf(box), boxText);
    });
  });

  group('Enter that sent the name', () {
    final keys = <String, LogicalKeyboardKey>{
      'Enter': LogicalKeyboardKey.enter,
      'the keypad\'s Enter': LogicalKeyboardKey.numpadEnter,
    };

    /// Has [name] in the field over [word]; the change is prepared once the result is completed.
    Future<Completer<LspLocation?>> typeName(
      WidgetTester tester,
      CodeRenameBench bench,
      String word,
      String name,
    ) async {
      final checked = Completer<LspLocation?>();
      bench.analysis.onOverridden = (path, position) => checked.future;
      await bench.pump(tester);
      await bench.caretOn(tester, word);
      await bench.pressRename(tester);
      await typeText(tester, name);
      return checked;
    }

    /// Repeats [key], which is down.
    Future<void> repeat(WidgetTester tester, CodeRenameBench bench, LogicalKeyboardKey key) async {
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(key);
        await bench.settle(tester);
      }
    }

    /// Enter is the code's again: a line break in [path], which is shown.
    Future<void> expectLineBreak(
      WidgetTester tester,
      CodeRenameBench bench, [
      String path = box,
    ]) async {
      final lines = '\n'.allMatches(bench.textOf(path)).length;
      expect(bench.codeHasFocus, isTrue);
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect('\n'.allMatches(bench.textOf(path)).length, lines + 1);
    }

    for (final MapEntry(key: name, value: key) in keys.entries) {
      for (final wait in const <int>[100, 400]) {
        testRename('$name pressed again after $wait ms does nothing', (tester, bench) async {
          final checked = await typeName(tester, bench, 'twice', 'dbl');
          await pressKey(tester, key);
          await bench.settle(tester);
          await tester.pump(Duration(milliseconds: wait));
          expect(await pressKey(tester, key), isTrue);
          expect(bench.textOf(box), boxText);
          checked.complete(null);
          await bench.settle(tester);
          expect(bench.list, findsOneWidget);
          await pressKey(tester, key);
          await bench.settle(tester);
          expect(bench.files.files, twice);
          await expectLineBreak(tester, bench);
          await tester.pump(noticeDuration);
        });
      }

      testRename('$name held until the list is there does nothing more', (tester, bench) async {
        final checked = await typeName(tester, bench, 'twice', 'dbl');
        await tester.sendKeyDownEvent(key);
        await bench.settle(tester);
        await repeat(tester, bench, key);
        expect(bench.textOf(box), boxText);
        checked.complete(null);
        await bench.settle(tester);
        await repeat(tester, bench, key);
        expect(bench.list, findsOneWidget);
        await tester.sendKeyUpEvent(key);

        // The one that is held in the list then is not for the code either.
        await tester.sendKeyDownEvent(key);
        await bench.settle(tester);
        await tester.pump(const Duration(milliseconds: 300));
        await repeat(tester, bench, key);
        await tester.sendKeyUpEvent(key);
        expect(bench.list, findsNothing);
        expect(bench.files.files, twice);
        expect(bench.textOf(box), twice[box]);
        await expectLineBreak(tester, bench);
        await tester.pump(noticeDuration);
      });

      for (final again in const <bool>[false, true]) {
        testRename('$name${again ? ', pressed again and' : ''} held while one file changes', (
          tester,
          bench,
        ) async {
          final checked = await typeName(tester, bench, 'value', 'area');
          await tester.sendKeyDownEvent(key);
          await bench.settle(tester);
          if (again) {
            await tester.sendKeyUpEvent(key);
            await tester.sendKeyDownEvent(key);
          }
          await repeat(tester, bench, key);
          checked.complete(null);
          await bench.settle(tester);
          await repeat(tester, bench, key);
          expect(bench.textOf(box), boxText.replaceAll('value', 'area'));
          await tester.sendKeyUpEvent(key);
          await expectLineBreak(tester, bench);
        });
      }
    }

    for (final MapEntry(key: name, value: key) in keys.entries) {
      for (final (where, word, to) in const <(String, String, String)>[
        ('one file is written', 'value', 'area'),
        ('the files of the list are written', 'twice', 'dbl'),
      ]) {
        testRename('$name pressed again and held while $where', (tester, bench) async {
          final checked = await typeName(tester, bench, word, to);
          checked.complete(null);
          final writing = Completer<void>();
          bench.files.onWrite = (path) => writing.future;
          await pressKey(tester, key);
          await bench.settle(tester);
          if (bench.list.evaluate().isNotEmpty) {
            await pressKey(tester, key);
            await bench.settle(tester);
            await tester.pump(const Duration(milliseconds: 300));
          }
          expect(bench.workspace.changes.busy, isTrue);
          expect(bench.codeHasFocus, isTrue);

          expect(await tester.sendKeyDownEvent(key), isTrue);
          await repeat(tester, bench, key);
          expect(bench.textOf(box), boxText);
          writing.complete();
          await bench.settle(tester);
          await repeat(tester, bench, key);
          await tester.sendKeyUpEvent(key);
          expect(bench.textOf(box), boxText.replaceAll(word, to));
          expect(bench.files.files[box], boxText.replaceAll(word, to));
          await expectLineBreak(tester, bench);
          await tester.pump(noticeDuration);
        });
      }

      testRename('$name held in the list while the file gets its new name', (tester, bench) async {
        final checked = await typeName(tester, bench, 'Box', 'Crate');
        checked.complete(null);
        await pressKey(tester, key);
        await bench.settle(tester);
        expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
        await tester.sendKeyDownEvent(key);
        await bench.settle(tester);
        await tester.pump(const Duration(milliseconds: 300));
        await repeat(tester, bench, key);
        await tester.sendKeyUpEvent(key);
        expect(bench.files.files, renamed);
        expect(bench.textOf(crate), renamed[crate]);
        await expectLineBreak(tester, bench, crate);
        await tester.pump(noticeDuration);
      });

      testRename('$name held in the list of references that opens a file', (tester, bench) async {
        await bench.pump(tester);
        await bench.caretOn(tester, 'twice');
        bench.analysis.onReferences = (path, text, position) => <LspLocation>[
          for (final line in const <int>[0, 2])
            LspLocation(
              path: app,
              range: LspRange(
                start: LspPosition(line: line, character: 0),
                end: LspPosition(line: line, character: 3),
              ),
            ),
        ];
        await pressKey(tester, LogicalKeyboardKey.f12, shift: true);
        await bench.settle(tester);
        await tester.sendKeyDownEvent(key);
        // The system sends it to the field as this.
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await bench.settle(tester);
        await tester.pump(const Duration(milliseconds: 300));
        expect(bench.workspace.tabs.active!.path, app);
        expect(bench.codeHasFocus, isTrue);
        await repeat(tester, bench, key);
        await tester.sendKeyUpEvent(key);
        expect(bench.textOf(app), appText);
        await expectLineBreak(tester, bench, app);
      });
    }

    testRename('held with the old name in the field', (tester, bench) async {
      await typeName(tester, bench, 'twice', 'twice');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await bench.settle(tester);
      expect(bench.field, findsNothing);
      await repeat(tester, bench, LogicalKeyboardKey.enter);
      expect(bench.textOf(box), boxText);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await expectLineBreak(tester, bench);
    });

    testRename('is the code\'s again after Esc dropped the rename', (tester, bench) async {
      final checked = await typeName(tester, bench, 'twice', 'dbl');
      await pressKey(tester, LogicalKeyboardKey.enter);
      await bench.settle(tester);
      await pressKey(tester, LogicalKeyboardKey.escape);
      await expectLineBreak(tester, bench);
      checked.complete(null);
      await bench.settle(tester);
      expect(bench.list, findsNothing);
    });

    testRename('is the code\'s before the field opens, also held', (tester, bench) async {
      final start = Completer<DartRenameStart?>();
      await bench.pump(tester);
      await bench.caretOn(tester, 'twice');
      bench.analysis.onPrepareRename = (path, text, position) => start.future;
      await bench.pressRename(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await repeat(tester, bench, LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect('\n'.allMatches(bench.textOf(box)).length, '\n'.allMatches(boxText).length + 4);
      start.complete(null);
      await bench.settle(tester);
      expect(bench.field, findsNothing);
    });
  });

  group('while the change is prepared', () {
    final searching = find.text('Searching…');

    testRename('"Searching…" at the bottom after 300 ms, not behind the list', (
      tester,
      bench,
    ) async {
      final checked = Completer<LspLocation?>();
      bench.analysis.onOverridden = (path, position) => checked.future;
      await bench.pump(tester);
      await bench.rename(tester, 'twice', 'dbl');
      expect(bench.field, findsNothing);
      expect(searching, findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      expect(searching, findsOneWidget);
      expect(tester.getRect(searching).top, greaterThan(700));

      checked.complete(null);
      await bench.settle(tester);
      expect(bench.list, findsOneWidget);
      expect(searching, findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(searching, findsNothing);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await bench.settle(tester);
      expect(bench.files.files, twice);
    });

    testRename('Esc drops it, once: the next Esc is not the rename\'s', (tester, bench) async {
      final checked = Completer<LspLocation?>();
      bench.analysis.onOverridden = (path, position) => checked.future;
      await bench.pump(tester);
      await bench.rename(tester, 'twice', 'dbl');
      await tester.pump(const Duration(milliseconds: 300));
      expect(await pressKey(tester, LogicalKeyboardKey.escape), isTrue);
      expect(searching, findsNothing);
      expect(await pressKey(tester, LogicalKeyboardKey.escape), isFalse);
      checked.complete(null);
      await bench.settle(tester);
      expect(bench.list, findsNothing);
      expect(bench.files.files, original);
    });

    testRename('no list when the tab changes in the frame of the answer', (tester, bench) async {
      final checked = Completer<LspLocation?>();
      bench.analysis.onOverridden = (path, position) => checked.future;
      await bench.pump(tester);
      await bench.workspace.tabs.open(page);
      bench.workspace.tabs.activate(box);
      await bench.settle(tester);
      await bench.rename(tester, 'twice', 'dbl');
      bench.workspace.tabs.activate(page);
      checked.complete(null);
      await bench.settle(tester);
      expect(bench.list, findsNothing);
      expect(bench.files.files, original);
    });

    for (final (name, go) in <(String, Future<void> Function(WidgetTester, CodeRenameBench))>[
      ('an edit', (tester, bench) => typeText(tester, 'x')),
      ('the focus in the chat', (tester, bench) async => bench.chat.requestFocus()),
      ('Settings', (tester, bench) async => bench.covered.value = true),
    ]) {
      testRename('$name ends the "Searching…" with it', (tester, bench) async {
        final checked = Completer<LspLocation?>();
        bench.analysis.onOverridden = (path, position) => checked.future;
        await bench.pump(tester);
        await bench.rename(tester, 'twice', 'dbl');
        await tester.pump(const Duration(milliseconds: 300));
        expect(searching, findsOneWidget);
        await go(tester, bench);
        await tester.pump();
        await tester.pump();
        expect(find.text('Searching…', skipOffstage: false), findsNothing);
        checked.complete(null);
        await bench.settle(tester);
        expect(bench.list, findsNothing);
        expect(find.textContaining('meanwhile'), findsNothing);
      });
    }
  });

  group('"Undo" in the message', () {
    testRename('does the same from any tab', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await bench.show(tester, page);
      await tester.tap(undo, kind: PointerDeviceKind.mouse);
      await bench.settle(tester);
      expect(bench.files.files, original);
      expect(bench.textOf(box), boxText);
      expect(undo, findsNothing);
      expect(bench.workspace.tabs.active!.path, page);
      expect(bench.codeHasFocus, isTrue);
    });

    testRename('counts typing in the open file as a change; ⌘Z then still undoes everywhere', (
      tester,
      bench,
    ) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await typeText(tester, 'x');
      await tester.tap(undo, kind: PointerDeviceKind.mouse);
      await bench.settle(tester);
      expect(find.text('Not undone: box.dart changed since'), findsOneWidget);
      expect(bench.files.files, twice);

      await pressUndo(tester, bench);
      expect(bench.textOf(box), twice[box]);
      await pressUndo(tester, bench);
      expect(bench.files.files, original);
      await tester.pump(noticeDuration);
    });
  });

  group('while files are written', () {
    testRename('F2, ⌘Z and "Undo" do nothing', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      final writing = Completer<void>();
      bench.files.onWrite = (path) => writing.future;
      await pressUndo(tester, bench);
      expect(bench.workspace.changes.busy, isTrue);

      await pressKey(tester, LogicalKeyboardKey.keyZ, meta: true);
      await tester.tap(undo, kind: PointerDeviceKind.mouse);
      await bench.pressRename(tester);
      expect(bench.field, findsNothing);
      expect(find.textContaining('Not undone'), findsNothing);
      expect(find.text('Nothing to rename here'), findsNothing);
      expect(bench.textOf(box), twice[box]);

      writing.complete();
      await bench.settle(tester);
      expect(bench.files.files, original);
      // Nobody released the file meanwhile.
      await pressRedo(tester, bench);
      expect(bench.files.files, twice);
    });

    testRename('an edit stops the rename: the code changed, nothing is said of writing', (
      tester,
      bench,
    ) async {
      await bench.pump(tester);
      final writing = Completer<void>();
      bench.files.onWrite = (path) => writing.future;
      await bench.rename(tester, 'value', 'area');
      expect(bench.workspace.changes.busy, isTrue);
      await typeText(tester, 'x');
      final typed = bench.textOf(box);
      writing.complete();
      await bench.settle(tester);
      expect(find.text('The code changed meanwhile'), findsOneWidget);
      expect(find.textContaining('could not be written'), findsNothing);
      expect(bench.textOf(box), typed);
      expect(bench.files.files, original);
      await tester.pump(noticeDuration);
    });

    testRename('an edit stops the undo, which names the file', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      final writing = Completer<void>();
      bench.files.onWrite = (path) => writing.future;
      await pressUndo(tester, bench);
      await typeText(tester, 'x');
      writing.complete();
      await bench.settle(tester);
      expect(find.text('Not undone: box.dart changed since'), findsOneWidget);
      expect(bench.files.files, twice);
      await tester.pump(noticeDuration);
    });

    testRename('⌘Z does not take typing back in another tab either', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      await bench.show(tester, page);
      await typeText(tester, 'x');
      final typed = bench.textOf(page);
      final writing = Completer<void>();
      bench.files.onWrite = (path) => writing.future;
      await tester.tap(undo, kind: PointerDeviceKind.mouse);
      await bench.settle(tester);
      expect(bench.workspace.changes.busy, isTrue);
      await pressUndo(tester, bench);
      expect(bench.textOf(page), typed);

      writing.complete();
      await bench.settle(tester);
      expect(bench.files.files, original);
      await pressUndo(tester, bench);
      expect(bench.textOf(page), CodeRenameBench.pageText);
    });
  });

  group('⌘S while files are written', () {
    const spaced = 'int size =  0;';
    final unformatted = boxText.replaceFirst('int size = 0;', spaced);
    final files = <String, String>{box: unformatted};

    /// Has the formatter take the second space out of [spaced].
    void format(CodeRenameBench bench) => bench.analysis.onFormat = (path, text) => <LspTextEdit>[
      for (final (index, line) in text.split('\n').indexed)
        if (line.indexOf(spaced) case final at when at >= 0)
          LspTextEdit(
            range: LspRange(
              start: LspPosition(line: index, character: at + 11),
              end: LspPosition(line: index, character: at + 12),
            ),
            newText: '',
          ),
    ];

    Future<void> save(WidgetTester tester, CodeRenameBench bench) async {
      expect(bench.workspace.changes.busy, isTrue);
      expect(await pressKey(tester, LogicalKeyboardKey.keyS, meta: true), isTrue);
      await bench.settle(tester);
    }

    testRename('in one file: it is renamed, formatted and saved, without a message', (
      tester,
      bench,
    ) async {
      format(bench);
      await bench.pump(tester);
      final writing = Completer<void>();
      bench.files.onWrite = (path) => writing.future;
      await bench.rename(tester, 'value', 'area');
      await save(tester, bench);
      expect(bench.textOf(box), unformatted);
      writing.complete();
      await bench.settle(tester);

      expect(find.byType(CodeMessage), findsNothing);
      expect(bench.textOf(box), boxText.replaceAll('value', 'area'));
      expect(bench.files.files[box], bench.textOf(box));
      expect(bench.tab(box).unsaved, isFalse);
    }, files: files);

    testRename('in more: ⌘Z takes the formatting back, then the rename', (tester, bench) async {
      format(bench);
      await bench.pump(tester);
      final writing = Completer<void>();
      bench.files.onWrite = (path) => writing.future;
      await renameTwice(tester, bench);
      await save(tester, bench);
      writing.complete();
      await bench.settle(tester);
      expect(find.text('The code changed meanwhile'), findsNothing);
      expect(find.text('Renamed: 2 places in 2 files'), findsOneWidget);
      expect(bench.files.files, twice);
      expect(bench.tab(box).unsaved, isFalse);

      await pressUndo(tester, bench);
      expect(bench.textOf(box), unformatted.replaceAll('twice', 'dbl'));
      expect(bench.tab(box).unsaved, isTrue);
      await pressUndo(tester, bench);
      // The file with unsaved edits stays as it is on disk.
      expect(bench.textOf(box), unformatted);
      expect(bench.files.files, <String, String>{...original, box: twice[box]!});
      await tester.pump(noticeDuration);
    }, files: files);

    testRename('by an undo: it is undone, then formatted', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      format(bench);
      final writing = Completer<void>();
      bench.files.onWrite = (path) => writing.future;
      await pressUndo(tester, bench);
      await save(tester, bench);
      writing.complete();
      await bench.settle(tester);
      expect(find.textContaining('Not undone'), findsNothing);
      expect(bench.files.files, original);
      expect(bench.tab(box).unsaved, isFalse);
      await tester.pump(noticeDuration);
    }, files: files);

    testRename('and the tab is closed without saving: its edits are not written', (
      tester,
      bench,
    ) async {
      await bench.pump(tester);
      await bench.show(tester, box);
      final document = bench.tab(box);
      document.editing.replaceAll('int size = 0;', 'int size = 1;');
      await bench.settle(tester);
      final writing = Completer<void>();
      bench.files.onWrite = (path) => writing.future;
      await renameTwice(tester, bench);
      await save(tester, bench);
      expect(bench.workspace.tabs.close(box, discard: true), isTrue);
      await bench.settle(tester);
      writing.complete();
      await bench.settle(tester);
      expect(document.disposed, isTrue);
      expect(bench.files.files[box], isNot(contains('int size = 1;')));
      await tester.pump(noticeDuration);
    });

    testRename('a format answer that comes during an undo does not stop it', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      final answer = Completer<List<LspTextEdit>?>();
      format(bench);
      final edits = bench.analysis.onFormat!;
      late String asked;
      bench.analysis.onFormat = (path, text) {
        asked = text;
        return answer.future;
      };
      expect(await pressKey(tester, LogicalKeyboardKey.keyS, meta: true), isTrue);
      final writing = Completer<void>();
      bench.files.onWrite = (path) => writing.future;
      await pressUndo(tester, bench);
      expect(bench.workspace.changes.busy, isTrue);
      answer.complete(await edits(box, asked));
      await bench.settle(tester);
      writing.complete();
      await bench.settle(tester);
      expect(find.textContaining('Not undone'), findsNothing);
      expect(bench.files.files, <String, String>{...original, box: unformatted});
      expect(bench.textOf(box), unformatted);
      expect(bench.tab(box).unsaved, isFalse);
      await tester.pump(noticeDuration);
    }, files: files);

    for (final isClosed in const <bool>[false, true]) {
      testRename(
        isClosed
            ? 'and the project is closed: nothing is formatted'
            : 'and the file gets its new name: its old tab is not formatted',
        (tester, bench) async {
          format(bench);
          await bench.pump(tester);
          final formatted = <String>[];
          final format_ = bench.analysis.onFormat!;
          bench.analysis.onFormat = (path, text) {
            formatted.add(path);
            return format_(path, text);
          };
          final writing = Completer<void>();
          bench.files.onWrite = (path) => writing.future;
          await bench.renameAll(tester, 'Box', 'Crate');
          await save(tester, bench);
          if (isClosed) {
            await tester.pumpWidget(const SizedBox.shrink());
            bench.workspace.dispose();
          }
          writing.complete();
          await bench.settle(tester);
          expect(formatted, isEmpty);
          expect(bench.files.files, <String, String>{
            ...renamed,
            crate: unformatted.replaceAll('Box', 'Crate'),
          });
          expect(tester.takeException(), isNull);
          if (!isClosed) {
            expect(find.text('The code changed meanwhile'), findsNothing);
            expect(bench.tab(crate).unsaved, isFalse);
          }
          await tester.pump(noticeDuration);
        },
        files: files,
      );
    }
  });

  group('the message is of the project', () {
    testRename('it goes on while the code is away', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      bench.shown.value = false;
      await tester.pump(const Duration(seconds: 4));
      expect(undo, findsNothing);
      bench.shown.value = true;
      await bench.settle(tester);
      expect(undo, findsOneWidget);
      await tester.tap(undo, kind: PointerDeviceKind.mouse);
      await bench.settle(tester);
      expect(bench.files.files, original);
      expect(undo, findsNothing);
    });

    testRename('and its 10 s with it', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      bench.shown.value = false;
      await tester.pump(noticeDuration);
      bench.shown.value = true;
      await bench.settle(tester);
      expect(undo, findsNothing);
      expect(find.textContaining('Renamed'), findsNothing);
    });

    testRename('a rename that ends while the code is away is told after', (tester, bench) async {
      await bench.pump(tester);
      final writing = Completer<void>();
      bench.files.onWrite = (path) => writing.future;
      await renameTwice(tester, bench);
      bench.shown.value = false;
      await bench.settle(tester);
      writing.complete();
      await bench.settle(tester);
      expect(bench.files.files, twice);
      bench.shown.value = true;
      await bench.settle(tester);
      expect(find.text('Renamed: 2 places in 2 files'), findsOneWidget);
    });

    for (final (name, breaks) in <(String, bool Function(String, {required bool again}))>[
      ('that work', (path, {required again}) => false),
      ('that fail', (path, {required again}) => true),
      ('that leave half a change', (path, {required again}) => path == box || again),
    ]) {
      testRename('a project closed during writes $name hears nothing', (tester, bench) async {
        await bench.pump(tester);
        final writing = Completer<void>();
        final written = <String>{};
        bench.files.onWrite = (path) async {
          await writing.future;
          if (breaks(path, again: !written.add(path))) throw const io.FileSystemException('Broken');
        };
        await renameTwice(tester, bench);
        await tester.pumpWidget(const SizedBox.shrink());
        final renames = bench.workspace.renames;
        bench.workspace.dispose();
        await bench.settle(tester);
        writing.complete();
        await bench.settle(tester);
        expect((renames.message, renames.failure), (null, null));
        await tester.pump(noticeDuration);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('files that could not be put back', () {
    /// Fails the write of [box], and every write that puts [app] back.
    void failHalfway(CodeRenameBench bench) {
      final written = <String>{};
      bench.files.onWrite = (path) {
        if (path == box || !written.add(path)) throw const io.FileSystemException('Broken');
      };
    }

    testRename('are named until the message is closed', (tester, bench) async {
      await bench.pump(tester);
      failHalfway(bench);
      await renameTwice(tester, bench);
      const message = 'lib/box.dart could not be written, the change stays in: lib/app.dart';
      expect(find.text(message), findsOneWidget);
      expect(bench.files.files[app], twice[app]);
      expect(bench.textOf(box), boxText);

      await tester.pump(const Duration(minutes: 5));
      expect(find.text(message), findsOneWidget);
      // Another message does not take its place.
      bench.files.onWrite = null;
      await bench.rename(tester, 'value', 'area');
      expect(find.text(message), findsOneWidget);
      await tester.tap(find.byTooltip('Close'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(find.text(message), findsNothing);
    });

    testRename('also after the code was away', (tester, bench) async {
      await bench.pump(tester);
      failHalfway(bench);
      await renameTwice(tester, bench);
      expect(find.textContaining('the change stays in'), findsOneWidget);
      bench.shown.value = false;
      await tester.pump(const Duration(minutes: 1));
      bench.shown.value = true;
      await bench.settle(tester);
      expect(find.textContaining('the change stays in'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      bench.shown.value = false;
      await tester.pump();
      bench.shown.value = true;
      await bench.settle(tester);
      expect(find.textContaining('the change stays in'), findsNothing);
    });

    for (final (name, leave, comeBack)
        in <(String, void Function(CodeRenameBench), void Function(CodeRenameBench))>[
          ('Chat', (bench) => bench.shown.value = false, (bench) => bench.shown.value = true),
          (
            'Settings',
            (bench) => bench.covered.value = true,
            (bench) => bench.covered.value = false,
          ),
        ]) {
      for (final isUndo in const <bool>[false, true]) {
        testRename('while $name covers the code${isUndo ? ', by an undo' : ''}', (
          tester,
          bench,
        ) async {
          await bench.pump(tester);
          if (isUndo) await renameTwice(tester, bench);
          final writing = Completer<void>();
          final written = <String>{};
          bench.files.onWrite = (path) async {
            await writing.future;
            if (path == box || !written.add(path)) throw const io.FileSystemException('Broken');
          };
          await (isUndo ? pressUndo(tester, bench) : renameTwice(tester, bench));
          leave(bench);
          await bench.settle(tester);
          writing.complete();
          await bench.settle(tester);
          comeBack(bench);
          await bench.settle(tester);
          expect(
            find.textContaining(isUndo ? 'the change was undone in' : 'the change stays in'),
            findsOneWidget,
          );
        });
      }
    }

    testRename('are named too when an edit stopped the rename', (tester, bench) async {
      await bench.pump(tester);
      final writing = Completer<void>();
      final written = <String>{};
      bench.files.onWrite = (path) async {
        await writing.future;
        if (path == app && !written.add(path)) throw const io.FileSystemException('Broken');
      };
      await renameTwice(tester, bench);
      await typeText(tester, 'x');
      writing.complete();
      await bench.settle(tester);
      expect(
        find.text('lib/box.dart could not be written, the change stays in: lib/app.dart'),
        findsOneWidget,
      );
      expect(find.text('The code changed meanwhile'), findsNothing);
    });

    testRename('by ⌘Z too', (tester, bench) async {
      await bench.pump(tester);
      await renameTwice(tester, bench);
      failHalfway(bench);
      await pressUndo(tester, bench);
      expect(
        find.text('lib/box.dart could not be written, the change was undone in: lib/app.dart'),
        findsOneWidget,
      );
      expect(bench.files.files[app], appText);
      // Nothing to undo any more.
      expect(undo, findsNothing);
    });

    testRename(
      'ten of them at most',
      (tester, bench) async {
        await bench.pump(tester);
        failHalfway(bench);
        await renameTwice(tester, bench);
        final message = tester.widget<CodeMessage>(
          find.byWidgetPredicate(
            (widget) => widget is CodeMessage && widget.text.contains('the change stays in'),
          ),
        );
        expect(message.text, endsWith('…'));
        expect('.dart'.allMatches(message.text.split(': ').last), hasLength(10));
      },
      files: <String, String>{
        for (var i = 0; i < 20; i++) '/p/lib/more_$i.dart': 'final a = Box().twice();\n',
      },
    );

    testRename('and what the editor says is above them', (tester, bench) async {
      await bench.pump(tester, size: const Size(700, 500));
      failHalfway(bench);
      await renameTwice(tester, bench);
      final failure = find.byWidgetPredicate(
        (widget) => widget is CodeMessage && widget.text.contains('the change stays in'),
      );
      // More than one line.
      expect(tester.getSize(failure).height, greaterThan(50));
      bench.tab(box).editing.selection = const CodeLineSelection.collapsed(index: 2, offset: 0);
      await bench.pressRename(tester);
      expect(
        tester.getRect(find.text('Nothing to rename here')).bottom,
        lessThan(tester.getRect(failure).top),
      );
      await tester.pump(CodeEditorView.messageDuration);
    });
  });

  testRename('a file opened from the list of tabs keeps its other documents', (
    tester,
    bench,
  ) async {
    await bench.pump(tester, open: <String>[page, app, box]);
    await bench.renameAll(tester, 'Box', 'Crate');
    final tabs = bench.workspace.tabs.tabs;
    expect(tabs.map((tab) => tab.path), <String>[page, app, crate]);
    expect(tabs.map((tab) => tab.kind).toSet(), <CodeDocumentKind>{CodeDocumentKind.text});
    expect(tabs.any((tab) => tab.unsaved), isFalse);
  });
}
