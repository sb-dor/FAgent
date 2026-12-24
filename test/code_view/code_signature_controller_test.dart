import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_signature.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/code_signature_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_dart_analysis_repository.dart';

void main() {
  const path = '/p/lib/main.dart';
  const foo = DartSignature(label: 'foo(int a)', parameters: <(int, int)>[(4, 9)], active: 0);
  const bar = DartSignature(label: 'bar(int b)', parameters: <(int, int)>[(4, 9)], active: 0);

  late MemoryDartAnalysisRepository analysis;
  late MemoryCodeFilesRepository files;
  late CodeDocument document;
  late CodeSignatureController signature;
  late int notified;

  /// Where the analysis was asked, the oldest first.
  late List<LspPosition> asked;

  /// The requests not answered yet, the oldest first.
  late List<Completer<DartSignature?>> waiting;

  setUp(() {
    asked = <LspPosition>[];
    waiting = <Completer<DartSignature?>>[];
    notified = 0;
    analysis = MemoryDartAnalysisRepository()
      ..onSignature = (path, text, position) {
        asked.add(position);
        final answer = Completer<DartSignature?>();
        waiting.add(answer);
        return answer.future;
      };
  });

  /// Runs [body] on a fake clock with the caret at the end of [text].
  void testSignature(String description, void Function(FakeAsync async) body, {String text = ''}) =>
      test(description, () {
        fakeAsync((async) {
          files = MemoryCodeFilesRepository(files: <String, String>{path: text});
          CodeDocument.open(path, files: files).then((opened) => document = opened).ignore();
          async.flushMicrotasks();
          final lines = document.editing.codeLines;
          document.editing.selection = CodeLineSelection.collapsed(
            index: lines.length - 1,
            offset: lines.last.length,
          );
          signature = CodeSignatureController(document: document, analysis: analysis)
            ..addListener(() => notified++);
          body(async);
          signature.dispose();
          document.dispose();
          expect(async.pendingTimers, isEmpty);
        });
      });

  void type(String text) => document.editing.replaceSelection(text);

  void caretAt(int offset, {int line = 0}) =>
      document.editing.selection = CodeLineSelection.collapsed(index: line, offset: offset);

  void wait(FakeAsync async, int milliseconds) =>
      async.elapse(Duration(milliseconds: milliseconds));

  void answer(FakeAsync async, DartSignature? value) {
    waiting.removeAt(0).complete(value);
    async.flushMicrotasks();
  }

  /// Types `(` and shows [foo].
  void open(FakeAsync async) {
    type('(');
    wait(async, 50);
    answer(async, foo);
    expect(signature.signature, same(foo));
    asked.clear();
    notified = 0;
  }

  for (final character in const <String>['(', ',']) {
    testSignature('$character before the caret asks after 50 ms', (async) {
      type(character);
      wait(async, 49);
      expect(asked, isEmpty);

      wait(async, 1);
      expect(asked, const <LspPosition>[LspPosition(line: 0, character: 4)]);
      expect(analysis.calls.last, ('signature', path, 'foo$character'));
      expect(signature.signature, isNull);

      answer(async, foo);
      expect(signature.signature, same(foo));
      expect(notified, 1);
    }, text: 'foo');
  }

  testSignature('an edit of the app that leaves , before the caret asks nothing', (async) {
    caretAt(5);
    const comma = LspTextEdit(
      range: LspRange(
        start: LspPosition(line: 0, character: 5),
        end: LspPosition(line: 0, character: 5),
      ),
      newText: ',',
    );
    final edits = <LspTextEdit>[comma];
    document.changeAsApp(edits, () => applyTextEdits(document.editing, edits));
    expect(document.editing.codeLines.first.text, 'foo(a,');
    expect(document.editing.selection.extentOffset, 6);
    wait(async, 1000);
    expect(asked, isEmpty);

    // Typing after it does.
    type(',');
    wait(async, 50);
    expect(asked, hasLength(1));
    answer(async, null);
  }, text: 'foo(a\n)');

  testSignature('a letter with no card open asks nothing', (async) {
    type('a');
    wait(async, 1000);
    caretAt(0);
    wait(async, 1000);

    expect(asked, isEmpty);
  }, text: 'foo(');

  testSignature('the caret moved after ( without an edit asks nothing', (async) {
    caretAt(4);
    wait(async, 1000);

    expect(asked, isEmpty);
  }, text: 'foo()');

  testSignature('offer asks after 50 ms when the caret is after (', (async) {
    caretAt(4);
    signature.offer();
    wait(async, 50);
    expect(asked, const <LspPosition>[LspPosition(line: 0, character: 4)]);
  }, text: 'foo()');

  testSignature('offer asks nothing elsewhere or with a selection', (async) {
    signature.offer();
    wait(async, 1000);
    document.editing.selection = const CodeLineSelection(
      baseIndex: 0,
      baseOffset: 0,
      extentIndex: 0,
      extentOffset: 4,
    );
    signature.offer();
    wait(async, 1000);

    expect(asked, isEmpty);
  }, text: 'foo()');

  group('an edit that is not typing opens nothing:', () {
    const block = 'void a() {\n  x;\n}\n';

    /// [edit] with the caret at [column] of the last line; again after Esc on an open card.
    void testEdit(
      String description, {
      required String text,
      required int column,
      required void Function(FakeAsync async) edit,
      String? gives,
    }) {
      for (final afterEsc in const <bool>[false, true]) {
        testSignature('$description${afterEsc ? ', after Esc' : ''}', (async) {
          caretAt(column, line: document.editing.codeLines.length - 1);
          if (afterEsc) {
            signature.trigger();
            answer(async, foo);
            signature.dismiss();
            asked.clear();
          }
          edit(async);
          wait(async, 1000);

          if (gives != null) expect(document.editing.text, gives);
          final caret = document.editing.selection;
          final line = document.editing.codeLines[caret.extentIndex].text;
          expect('(,', contains(line[caret.extentOffset - 1]));
          expect(asked, isEmpty);
          expect(signature.signature, isNull);
        }, text: text);
      }
    }

    void reload(FakeAsync async, String text) {
      files.put(path, text, notify: false);
      document.reloadFromDisk().ignore();
      async.flushMicrotasks();
    }

    testEdit(
      'a reload that changes another line',
      text: 'a;\nfoo()',
      column: 4,
      edit: (async) => reload(async, 'b;\nfoo()'),
      gives: 'b;\nfoo()',
    );
    testEdit(
      'a reload that changes the line of the caret',
      text: 'a;\nfoo(1, 2)',
      column: 6,
      edit: (async) => reload(async, 'a;\nfoo(3, 4)'),
      gives: 'a;\nfoo(3, 4)',
    );
    testEdit(
      'format edits above',
      text: 'a( );\nfoo()',
      column: 4,
      edit: (_) => applyTextEdits(document.editing, const <LspTextEdit>[
        LspTextEdit(
          range: LspRange(
            start: LspPosition(line: 0, character: 2),
            end: LspPosition(line: 0, character: 3),
          ),
          newText: '',
        ),
      ]),
      gives: 'a();\nfoo()',
    );
    testEdit(
      'format edits on the line of the caret',
      text: 'foo( 1,2)',
      column: 7,
      edit: (_) => applyTextEdits(document.editing, const <LspTextEdit>[
        LspTextEdit(
          range: LspRange(
            start: LspPosition(line: 0, character: 4),
            end: LspPosition(line: 0, character: 5),
          ),
          newText: '',
        ),
      ]),
      gives: 'foo(1,2)',
    );
    testEdit(
      'a fold above',
      text: '${block}foo()',
      column: 4,
      edit: (_) => document.editing.collapseChunk(0, 2),
    );
    testEdit(
      'a fold opened again',
      text: '${block}foo()',
      column: 4,
      edit: (async) {
        document.editing.collapseChunk(0, 2);
        wait(async, 100);
        document.unfoldAll();
      },
    );

    testSignature('a fold of the lines the caret is on', (async) {
      caretAt(0, line: 1);
      document.editing.collapseChunk(0, 2);
      wait(async, 1000);

      expect(asked, isEmpty);
    }, text: 'foo(\n\n);');
  });

  testSignature('an open card follows a reload', (async) {
    open(async);
    files.put(path, 'x;\nfoo(', notify: false);
    document.reloadFromDisk().ignore();
    async.flushMicrotasks();
    wait(async, 50);

    expect(asked, hasLength(1));
    expect(signature.signature, same(foo));
  }, text: 'x\nfoo');

  testSignature('a letter right after ( does not lose the card', (async) {
    type('(');
    wait(async, 30);
    type('a');
    wait(async, 50);
    expect(asked, const <LspPosition>[LspPosition(line: 0, character: 5)]);

    // Nor does one typed while the answer is on its way.
    type('b');
    answer(async, foo);
    expect(signature.signature, isNull);
    wait(async, 50);
    answer(async, foo);
    expect(signature.signature, same(foo));
  }, text: 'foo');

  testSignature('with the card open every edit and caret move asks again', (async) {
    open(async);

    type('a');
    wait(async, 50);
    expect(asked, const <LspPosition>[LspPosition(line: 0, character: 5)]);
    expect(signature.signature, same(foo), reason: 'it stays until the answer');
    expect(notified, 0);
    answer(async, foo);

    caretAt(4);
    wait(async, 50);
    expect(asked.last, const LspPosition(line: 0, character: 4));
    expect(asked, hasLength(2));
    answer(async, foo);
    expect(signature.signature, same(foo));
  }, text: 'foo');

  testSignature('fast typing asks once', (async) {
    open(async);

    for (final letter in const <String>['a', 'b', 'c']) {
      type(letter);
      wait(async, 20);
    }
    wait(async, 50);

    expect(asked, const <LspPosition>[LspPosition(line: 0, character: 7)]);
  }, text: 'foo');

  testSignature('null closes it, and the next letter asks nothing', (async) {
    open(async);
    type(')');
    wait(async, 50);
    answer(async, null);
    expect(signature.signature, isNull);
    expect(notified, 1);

    asked.clear();
    type(';');
    wait(async, 1000);
    expect(asked, isEmpty);
  }, text: 'foo');

  testSignature('an answer older than the last edit or move is dropped', (async) {
    open(async);
    type('a');
    wait(async, 50);
    type('b');
    answer(async, bar);
    expect(signature.signature, same(foo));

    wait(async, 50);
    caretAt(4);
    answer(async, null);
    expect(signature.signature, same(foo));

    wait(async, 50);
    answer(async, bar);
    expect(signature.signature, same(bar));
  }, text: 'foo');

  testSignature('trigger asks at once, wherever the caret is', (async) {
    signature.trigger();
    expect(asked, const <LspPosition>[LspPosition(line: 0, character: 5)]);

    answer(async, foo);
    expect(signature.signature, same(foo));
  }, text: 'foo(a');

  testSignature('trigger outside a call shows nothing', (async) {
    signature.trigger();
    answer(async, null);

    expect(signature.signature, isNull);
    expect(signature.asking, isFalse);
    expect(notified, 0);
  }, text: 'foo');

  testSignature('dismiss closes it and drops the answer on its way', (async) {
    open(async);
    type('a');
    wait(async, 50);
    signature.dismiss();
    expect(signature.signature, isNull);
    expect(notified, 1);

    answer(async, foo);
    expect(signature.signature, isNull);

    type('b');
    wait(async, 1000);
    expect(asked, hasLength(1));
  }, text: 'foo');

  testSignature('dismiss before the request goes out asks nothing', (async) {
    type('(');
    expect(signature.asking, isTrue);
    signature.dismiss();
    expect(signature.asking, isFalse);
    wait(async, 1000);

    expect(asked, isEmpty);
    expect(notified, 0);
  }, text: 'foo');

  testSignature('a selection closes it', (async) {
    open(async);
    document.editing.selection = const CodeLineSelection(
      baseIndex: 0,
      baseOffset: 0,
      extentIndex: 0,
      extentOffset: 3,
    );
    expect(signature.signature, isNull);
    wait(async, 1000);

    expect(asked, isEmpty);
  }, text: 'foo');

  testSignature('a nested call shows the inner one, after ) the outer one', (async) {
    open(async);
    type('bar(');
    wait(async, 50);
    answer(async, bar);
    expect(signature.signature, same(bar));

    type(')');
    wait(async, 50);
    answer(async, foo);
    expect(signature.signature, same(foo));
  }, text: 'foo');

  testSignature('the line counts folded lines', (async) {
    document.editing.collapseChunk(0, 3);
    caretAt(3, line: 1);
    wait(async, 1000);
    expect(asked, isEmpty);

    type('(');
    wait(async, 50);

    expect(document.editing.codeLines.length, 2);
    expect(asked, const <LspPosition>[LspPosition(line: 3, character: 4)]);
    expect(analysis.calls.last.$3, 'void a() {\n  x;\n}\nfoo(');
  }, text: 'void a() {\n  x;\n}\nfoo');

  testSignature('nothing is asked or shown after dispose', (async) {
    final own = CodeSignatureController(document: document, analysis: analysis);
    type('(');
    own.dispose();
    signature.dismiss();
    wait(async, 1000);
    expect(asked, isEmpty);

    final closed = CodeSignatureController(document: document, analysis: analysis)
      ..trigger()
      ..dispose();
    answer(async, foo);
    expect(closed.signature, isNull);
  }, text: 'foo');
}
