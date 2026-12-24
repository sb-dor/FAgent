import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/code_view/controller/action_edit.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_code_agent/code_view/controller/completion_edit.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/memory_dart_analysis_repository.dart';
import '../support/test_app.dart';

/// The undo steps of an open document: what the app changes is one, the typing before and after it
/// are others.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const path = '/p/lib/main.dart';

  LspTextEdit edit(int start, int end, String text, {int line = 0}) => LspTextEdit(
    range: LspRange(
      start: LspPosition(line: line, character: start),
      end: LspPosition(line: line, character: end),
    ),
    newText: text,
  );

  group('a document', () {
    late MemoryCodeFilesRepository files;
    late CodeDocument document;
    late CodeLineEditingController editing;

    /// Opens a file with [text], the caret at its end.
    Future<void> open(String text) async {
      files = MemoryCodeFilesRepository(files: <String, String>{path: text});
      document = await CodeDocument.open(path, files: files);
      addTearDown(document.dispose);
      editing = document.editing;
      editing.selection = CodeLineSelection.collapsed(
        index: editing.codeLines.length - 1,
        offset: editing.codeLines.last.length,
      );
    }

    /// Types [text] over the selection letter by letter, as the keyboard does.
    void type(String text, {VoidCallback? afterLetter}) {
      for (final letter in text.split('')) {
        final CodeLineSelection(:startOffset, :endOffset) = editing.selection;
        editing.edit(
          TextEditingValue(
            text: editing.startLine.text.replaceRange(startOffset, endOffset, letter),
            selection: TextSelection.collapsed(offset: startOffset + 1),
          ),
        );
        afterLetter?.call();
      }
    }

    /// Undoes and redoes everything, expecting [texts], the first one what the file had.
    void expectSteps(List<String> texts) {
      expect(editing.text, texts.last);
      for (final text in texts.reversed.skip(1)) {
        editing.undo();
        expect(editing.text, text);
      }
      expect(editing.canUndo, isFalse);
      for (final text in texts.skip(1)) {
        editing.redo();
        expect(editing.text, text);
      }
      expect(editing.canRedo, isFalse);
    }

    void complete(String text, {List<LspTextEdit> more = const <LspTextEdit>[]}) => applyCompletion(
      editing,
      DartCompletion(
        label: text,
        kind: DartCompletionKind.classType,
        insertText: text,
        additionalEdits: more,
      ),
      caret: LspPosition(
        line: editing.selection.extentIndex,
        character: editing.selection.extentOffset,
      ),
    );

    test('typing on one line is one step', () async {
      await open('');
      type('ab');
      type('cd');

      expectSteps(<String>['', 'abcd']);
    });

    test('typing on after a deleted letter stays in the step of the deletion', () async {
      await open('');
      type('abc');
      editing.deleteBackward();
      type('de');

      expectSteps(<String>['', 'abc', 'abde']);
    });

    test('typing after a fix of the ⌘. menu is a step of its own', () async {
      await open('');
      type('Text()');
      applyActionEdits(editing, <DartActionEdit>[(edit: edit(0, 0, 'const '), isSnippet: false)]);
      type(';');

      expectSteps(<String>['', 'Text()', 'const Text()', 'const Text();']);
    });

    test('typing in a "Wrap with…" of the ⌘. menu is a step of its own', () async {
      await open('');
      type('Text()');
      final session = applyActionEdits(editing, <DartActionEdit>[
        (edit: edit(0, 6, r'${1:widget}(child: ${2:Text()})'), isSnippet: true),
      ])!;
      type('Box', afterLetter: session.onEdit);

      expectSteps(<String>['', 'Text()', 'widget(child: Text())', 'Box(child: Text())']);
    });

    test('typing after formatting is a step of its own', () async {
      await open('');
      type('a  =1;');
      final analysis = MemoryDartAnalysisRepository()
        ..onFormat = (path, text) => <LspTextEdit>[edit(2, 3, ''), edit(4, 4, ' ')];
      expect(await formatDocument(document, analysis), isTrue);
      type('//');

      expectSteps(<String>['', 'a  =1;', 'a = 1;', 'a = 1;//']);
    });

    test('typing after a completion is a step of its own', () async {
      await open('');
      type('Str');
      complete('String');
      type(' s');

      expectSteps(<String>['', 'Str', 'String', 'String s']);
    });

    test('typing after a completion with edits elsewhere is a step of its own', () async {
      await open('');
      type('Uu');
      complete('Uuid', more: <LspTextEdit>[edit(0, 0, 'uuid.')]);
      type(' u');

      expectSteps(<String>['', 'Uu', 'uuid.Uuid', 'uuid.Uuid u']);
    });

    test('typing in a snippet is a step of its own, its mirrors in it', () async {
      await open('');
      type('pair');
      final session = applyCompletion(
        editing,
        const DartCompletion(
          label: 'pair',
          kind: DartCompletionKind.snippet,
          isSnippet: true,
          insertText: r'${1:foo} $1',
        ),
        caret: const LspPosition(line: 0, character: 4),
      )!;
      type('ab', afterLetter: session.onEdit);

      expectSteps(<String>['', 'pair', 'foo foo', 'ab ab']);
    });

    test('typing after a reload from disk is a step of its own', () async {
      await open('');
      type('a');
      files.put(path, 'b', notify: false);
      await document.reloadFromDisk();
      type('c');

      expectSteps(<String>['', 'a', 'b', 'bc']);
    });

    test('a caret that moves after the change makes no step', () async {
      await open('');
      type('ab');
      applyTextEdits(editing, <LspTextEdit>[edit(0, 0, 'x')]);
      editing
        ..selection = const CodeLineSelection.collapsed(index: 0, offset: 1)
        // The keyboard also reports a caret of its own, with the text as it is.
        ..edit(const TextEditingValue(text: 'xab', selection: TextSelection.collapsed(offset: 2)));
      type('y');

      expectSteps(<String>['', 'ab', 'xab', 'xayb']);
    });

    test('typing after an undo of the change replaces it', () async {
      await open('');
      type('ab');
      applyTextEdits(editing, <LspTextEdit>[edit(0, 0, 'x')]);
      editing.undo();
      type('cd');

      expectSteps(<String>['', 'ab', 'abcd']);
    });
  });

  testWidgets('⌘Z in the editor takes back first the typing, then the change', (tester) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final workspace = CodeWorkspace(
      projectId: 1,
      root: '/p',
      files: MemoryCodeFilesRepository(files: <String, String>{path: ''}),
      state: MemoryCodeViewStateRepository(),
      analysis: MemoryDartAnalysisRepository(),
      formatOnSave: () => false,
    );
    await tester.pumpWidget(testApp(CodeView(workspace: workspace, onOpenExternally: (_) {})));
    final document = (await tester.runAsync(() => workspace.tabs.open(path)))!;
    final editing = document.editing;
    Future<void> settle() async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    await settle();
    await tester.tap(find.byType(CodeEditor));
    await tester.pump();

    /// Sends [text] as the platform's keyboard does, a letter at a time.
    Future<void> type(String text) async {
      for (final letter in text.split('')) {
        final caret = editing.selection.extentOffset;
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.textInput.name,
          SystemChannels.textInput.codec.encodeMethodCall(
            MethodCall('TextInputClient.updateEditingStateWithDeltas', <Object?>[
              -1,
              <String, Object?>{
                'deltas': <Object?>[
                  <String, Object?>{
                    'oldText': editing.extentLine.text,
                    'deltaText': letter,
                    'deltaStart': caret,
                    'deltaEnd': caret,
                    'selectionBase': caret + 1,
                    'selectionExtent': caret + 1,
                    'composingBase': -1,
                    'composingExtent': -1,
                  },
                ],
              },
            ]),
          ),
          (_) {},
        );
        await tester.pump();
      }
    }

    Future<void> undo() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
      await tester.pump();
    }

    await type('ab');
    expect(editing.text, 'ab');
    applyTextEdits(editing, <LspTextEdit>[edit(0, 0, 'f('), edit(2, 2, ')')]);
    await tester.pump();
    await type('cd');
    expect(editing.text, 'f(ab)cd');

    await undo();
    expect(editing.text, 'f(ab)');
    await undo();
    expect(editing.text, 'ab');
    await undo();
    expect(editing.text, '');

    await tester.pumpWidget(const SizedBox.shrink());
    workspace.dispose();
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
