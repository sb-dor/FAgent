import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/dart_completion_controller.dart';
import 'package:flutter_code_agent/code_view/models/code_file.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:flutter_code_agent/snippets/models/snippet_template.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_dart_analysis_repository.dart';
import '../support/memory_snippets_repository.dart';

void main() {
  const path = '/p/lib/user_card.dart';
  const row = SnippetTemplate(
    prefixes: ['row', 'frow'],
    description: 'Row with children',
    body: r'Row(children: [$0])',
  );
  const card = SnippetTemplate(
    prefixes: ['fcard'],
    description: 'A widget named after the file',
    body: r'class ${TM_FILENAME_BASE/(.*)/${1:/pascalcase}/} {}',
  );
  const align = SnippetTemplate(
    prefixes: ['align'],
    description: 'An alignment',
    body: r'Main.${1|start,end,center,spaceBetween|}, ${2:name}',
  );
  const mirror = SnippetTemplate(
    prefixes: ['pair'],
    description: 'A plain mirror',
    body: r'${1:foo} $1 ${2:name}',
  );
  const macro = SnippetTemplate(
    prefixes: ['@macro', 'doc-macro'],
    description: 'A macro',
    body: '/// {@macro}',
  );
  const mine = SnippetTemplate(prefixes: ['rowdy'], description: 'My own', body: 'rowdy()');

  DartCompletion item(String label, {String? sort, String? detail}) => DartCompletion(
    label: label,
    kind: DartCompletionKind.classType,
    insertText: label,
    sortText: sort,
    detail: detail,
  );

  late MemoryDartAnalysisRepository analysis;
  late MemorySnippetsRepository snippets;
  late MemoryCodeFilesRepository files;
  late CodeDocument document;
  late DartCompletionController completion;
  late bool builtinSnippets;

  /// The requests not answered yet, the oldest first.
  late List<Completer<List<DartCompletion>>> waiting;

  setUp(() {
    builtinSnippets = true;
    waiting = <Completer<List<DartCompletion>>>[];
    analysis = MemoryDartAnalysisRepository(
      onComplete: (path, text, position) {
        final answer = Completer<List<DartCompletion>>();
        waiting.add(answer);
        return answer.future;
      },
    );
    snippets = MemorySnippetsRepository(
      SnippetLibrary(
        builtin: const <SnippetTemplate>[row, card, align, mirror, macro],
        user: const <SnippetTemplate>[mine],
      ),
    );
  });

  /// Runs [body] on a fake clock with the caret at the end of [text].
  void testCompletion(
    String description,
    void Function(FakeAsync async) body, {
    String text = '',
  }) => test(description, () {
    fakeAsync((async) {
      files = MemoryCodeFilesRepository(files: <String, String>{path: text});
      CodeDocument.open(path, files: files).then((opened) => document = opened).ignore();
      async.flushMicrotasks();
      completion = DartCompletionController(
        document: document,
        analysis: analysis,
        snippets: snippets,
        builtinSnippets: () => builtinSnippets,
      );
      final lines = document.editing.codeLines;
      document.editing.selection = CodeLineSelection.collapsed(
        index: lines.length - 1,
        offset: lines.last.length,
      );
      body(async);
      completion.dispose();
      document.dispose();
      expect(async.pendingTimers, isEmpty);
    });
  });

  int asked() => analysis.positions.length;

  List<String> labels() => <String>[for (final item in completion.items) item.label];

  String? highlighted() => completion.open ? completion.items[completion.highlighted].label : null;

  void type(String text) => document.editing.replaceSelection(text);

  void wait(FakeAsync async, int milliseconds) =>
      async.elapse(Duration(milliseconds: milliseconds));

  void answer(FakeAsync async, List<DartCompletion> items) {
    waiting.removeAt(0).complete(items);
    async.flushMicrotasks();
  }

  void accept(FakeAsync async) {
    completion.accept().ignore();
    async.flushMicrotasks();
  }

  /// Types [name], and Enter takes the snippet.
  void insert(FakeAsync async, String name) {
    type(name);
    wait(async, 300);
    expect(highlighted(), name);
    accept(async);
    waiting.clear();
    analysis.positions.clear();
  }

  group('the answer and the snippets', () {
    testCompletion('an answer after 100 ms gives one list', (async) {
      var lists = 0;
      completion.addListener(() => lists++);
      type('row');
      wait(async, 150);
      expect(completion.open, isFalse);

      answer(async, <DartCompletion>[item('Row')]);
      expect(labels(), <String>['row', 'Row', 'rowdy']);

      wait(async, 1000);
      expect(lists, 1);
      expect(asked(), 1);
    });

    testCompletion('without an answer the snippets come after 300 ms, then the full list', (async) {
      type('row');
      wait(async, 299);
      expect(completion.open, isFalse);
      wait(async, 1);
      expect(labels(), <String>['row', 'rowdy']);

      answer(async, <DartCompletion>[item('Row')]);
      expect(labels(), <String>['row', 'Row', 'rowdy']);
      expect(asked(), 1);
    });

    testCompletion('typing on narrows the open list at once', (async) {
      type('row');
      wait(async, 300);

      type('d');
      expect(labels(), <String>['rowdy']);
      type('x');
      expect(completion.open, isFalse);
    });

    testCompletion('an answer to an older word is dropped', (async) {
      type('ro');
      wait(async, 100);
      type('w');
      wait(async, 100);

      answer(async, <DartCompletion>[item('rose')]);
      expect(completion.open, isFalse);
      answer(async, <DartCompletion>[item('Row')]);
      expect(labels(), <String>['row', 'Row', 'rowdy']);
    });

    testCompletion('⌃Space asks at once, and without an answer shows the snippets', text: 'row', (
      async,
    ) {
      completion.trigger();
      async.flushMicrotasks();
      expect(asked(), 1);
      expect(completion.open, isFalse);

      wait(async, 300);
      expect(labels(), <String>['row', 'rowdy']);
    });

    testCompletion('a word that ends with a symbol asks nothing', (async) {
      type('doc-');
      expect(labels(), <String>['doc-macro']);
      for (final end in const <String>['\n@', '\nx =']) {
        type(end);
        expect(completion.open, isFalse);
      }

      wait(async, 1000);
      expect(asked(), 0);
    });

    testCompletion('an annotation has the entries of the server and the snippets', (async) {
      type('@m');
      wait(async, 50);
      expect(asked(), 1);

      answer(async, <DartCompletion>[item('mustCallSuper'), item('override')]);
      expect(labels(), <String>['@macro', 'mustCallSuper']);
    });

    testCompletion('a symbol after a word drops the answer about that word', (async) {
      type('doc');
      wait(async, 50);
      answer(async, <DartCompletion>[item('document')]);
      expect(labels(), <String>['document', 'doc-macro']);
      wait(async, 1000);

      type('-');
      expect(labels(), <String>['doc-macro']);
    });

    testCompletion('a short name with a dash keeps its row at the next letter', (async) {
      type('doc-');
      expect(highlighted(), 'doc-macro');

      type('m');
      wait(async, 50);
      answer(async, <DartCompletion>[item('main'), item('mixin')]);
      expect(labels(), <String>['doc-macro', 'main', 'mixin']);
      accept(async);
      expect(document.editing.text, '/// {@macro}');
    });

    testCompletion('a symbol without a snippet closes the list', (async) {
      type('row');
      wait(async, 300);

      type('(');
      expect(completion.open, isFalse);
      answer(async, <DartCompletion>[item('Row')]);
      expect(completion.open, isFalse);
    });
  });

  group('a server that sleeps', () {
    void sleep() => analysis
      ..status.value = const DartAnalysisStatus.idle()
      ..onComplete = (path, text, position) => const <DartCompletion>[];

    for (final up in const <DartAnalysisStatus>[
      DartAnalysisStatus.ready(),
      DartAnalysisStatus.analyzing(),
    ]) {
      testCompletion('the snippets are there at once, the rest when it is $up', (async) {
        sleep();
        type('row');
        wait(async, 50);
        expect(labels(), <String>['row', 'rowdy']);

        analysis.status.value = const DartAnalysisStatus.starting();
        wait(async, 1000);
        expect(asked(), 1);

        analysis
          ..onComplete = ((path, text, position) => <DartCompletion>[item('Row')])
          ..status.value = up;
        async.flushMicrotasks();
        expect(labels(), <String>['row', 'Row', 'rowdy']);

        analysis
          ..status.value = const DartAnalysisStatus.ready()
          ..status.value = const DartAnalysisStatus.analyzing();
        wait(async, 1000);
        expect(asked(), 2);
      });
    }

    testCompletion('a list closed meanwhile is not filled', (async) {
      sleep();
      type('row');
      wait(async, 50);
      completion.dismiss();

      analysis.status.value = const DartAnalysisStatus.ready();
      wait(async, 1000);

      expect(asked(), 1);
      expect(completion.open, isFalse);
    });

    testCompletion('without a snippet for the word there is no list to fill', (async) {
      sleep();
      type('Str');
      wait(async, 50);

      analysis.status.value = const DartAnalysisStatus.ready();
      wait(async, 1000);

      expect(asked(), 1);
      expect(completion.open, isFalse);
    });

    testCompletion('one that stops before it answers is asked again too', (async) {
      type('row');
      wait(async, 100);
      analysis.status.value = const DartAnalysisStatus.idle();
      answer(async, const <DartCompletion>[]);
      expect(labels(), <String>['row', 'rowdy']);

      analysis.status.value = const DartAnalysisStatus.ready();
      answer(async, <DartCompletion>[item('Row')]);
      expect(labels(), <String>['row', 'Row', 'rowdy']);
    });

    testCompletion('nothing is asked after dispose', (async) {
      sleep();
      type('row');
      wait(async, 50);
      completion.dispose();

      analysis.status.value = const DartAnalysisStatus.ready();
      wait(async, 1000);
      expect(asked(), 1);

      // For the test's own dispose.
      completion = DartCompletionController(document: document, analysis: analysis);
    });
  });

  group('the highlighted row', () {
    testCompletion('stays when the answer comes, also at another index', (async) {
      type('ro');
      wait(async, 300);
      expect(labels(), <String>['rowdy', 'row']);
      completion.move(1);

      answer(async, <DartCompletion>[item('Rose'), item('Row')]);

      expect(labels(), <String>['Rose', 'Row', 'rowdy', 'row']);
      expect(highlighted(), 'row');
    });

    testCompletion('is the first one without a move', (async) {
      type('ro');
      wait(async, 300);

      answer(async, <DartCompletion>[item('Rose')]);

      expect(highlighted(), 'Rose');
    });

    testCompletion('tells entries with one name apart', (async) {
      final answers = <DartCompletion>[
        item('Row', detail: 'a.dart'),
        item('Row', detail: 'b.dart'),
      ];
      analysis.onComplete = (path, text, position) => answers;
      type('Ro');
      wait(async, 50);
      completion
        ..move(1)
        ..trigger();
      async.flushMicrotasks();

      expect(completion.highlighted, 1);
    });

    testCompletion('is the first one again after a letter', (async) {
      type('ro');
      wait(async, 300);
      completion.move(1);

      type('w');
      expect(highlighted(), 'row');
      expect(completion.highlighted, 0);
      wait(async, 50);
      waiting.removeAt(0);
      answer(async, <DartCompletion>[item('ROW')]);
      expect(completion.highlighted, 0);
    });
  });

  group('Esc', () {
    testCompletion('while the answer is on its way: the list stays closed', (async) {
      type('row');
      wait(async, 300);
      completion.dismiss();
      expect(completion.open, isFalse);

      answer(async, <DartCompletion>[item('Row')]);
      wait(async, 1000);

      expect(completion.open, isFalse);
    });

    testCompletion('before there is a list: none opens', (async) {
      expect(completion.asking, isFalse);
      type('row');
      expect(completion.asking, isTrue);
      wait(async, 100);

      completion.dismiss();
      expect(completion.asking, isFalse);

      answer(async, <DartCompletion>[item('Row')]);
      wait(async, 1000);

      expect(completion.open, isFalse);
    });

    testCompletion('in a snippet drops the request too', (async) {
      insert(async, 'pair');
      type('Str');
      wait(async, 100);
      completion.endSnippet();

      answer(async, <DartCompletion>[item('String')]);

      expect(completion.open, isFalse);
      expect(completion.snippet, isNull);
    });
  });

  group('inserting', () {
    testCompletion('Enter on a snippet, and undo gives the word back', text: 'x = ', (async) {
      type('row');
      wait(async, 300);
      accept(async);

      expect(document.editing.text, 'x = Row(children: [])');
      expect(document.editing.selection.extentOffset, 'x = Row(children: ['.length);
      answer(async, <DartCompletion>[item('Row')]);
      wait(async, 1000);
      expect(completion.open, isFalse);
      expect(asked(), 1);

      document.editing.undo();
      expect(document.editing.text, 'x = row');
    });

    testCompletion('a snippet can name the class after the file', (async) {
      insert(async, 'fcard');

      expect(document.editing.text, 'class UserCard {}');
    });

    testCompletion('below a folded block', text: 'void a() {\n  x;\n}\n', (async) {
      document.editing
        ..collapseChunk(0, 2)
        ..selection = const CodeLineSelection.collapsed(index: 2, offset: 0);
      insert(async, 'row');

      expect(document.editing.text, 'void a() {\n  x;\n}\nRow(children: [])');
    });

    DartCompletion serverSnippet(String name, String body, int start) => DartCompletion(
      label: name,
      kind: DartCompletionKind.snippet,
      insertText: body,
      isSnippet: true,
      edit: LspTextEdit(
        range: LspRange(
          start: LspPosition(line: 1, character: start),
          end: LspPosition(line: 1, character: start + name.length),
        ),
        newText: body,
      ),
    );

    testCompletion("the server's snippet has the indentation of its line already", (async) {
      type('for');
      wait(async, 50);
      answer(async, <DartCompletion>[serverSnippet('for', 'for (\$1) {\n    \$0\n  }', 2)]);
      accept(async);

      expect(document.editing.text, 'a() {\n  for () {\n    \n  }');
    }, text: 'a() {\n  ');

    testCompletion('one it sends without indentation gets it', (async) {
      type('main');
      wait(async, 50);
      answer(async, <DartCompletion>[serverSnippet('main', 'void main() {\n  \$0\n}', 2)]);
      accept(async);

      expect(document.editing.text, 'a();\n  void main() {\n    \n  }');
    }, text: 'a();\n  ');

    testCompletion("a user's snippet that looks indented still gets the indentation", (async) {
      snippets.library.value = SnippetLibrary(
        user: const <SnippetTemplate>[
          SnippetTemplate(prefixes: ['iff'], description: 'If', body: 'if (x)\n  y();'),
        ],
      );
      insert(async, 'iff');

      expect(document.editing.text, 'a();\n  if (x)\n    y();');
    }, text: 'a();\n  ');

    group('while the import is looked up', () {
      const uuid = DartCompletion(
        label: 'Uuid',
        kind: DartCompletionKind.classType,
        insertText: 'Uuid',
        data: 1,
      );

      /// Types `Uu` after [text] and accepts `Uuid`; [meanwhile] happens before the import is known.
      void testLookup(
        String description,
        void Function() meanwhile, {
        required String gives,
        String text = '',
      }) => testCompletion(description, (async) {
        final resolved = Completer<DartCompletion>();
        analysis.onResolve = (_) => resolved.future;
        type('Uu');
        wait(async, 50);
        answer(async, const <DartCompletion>[uuid]);
        accept(async);

        meanwhile();
        resolved.complete(uuid);
        async.flushMicrotasks();

        expect(document.editing.text, gives);
        if (!gives.endsWith('Uuid')) return;
        wait(async, 1000);
        expect(completion.open, isFalse);
        expect(completion.asking, isFalse);
      }, text: text);

      testLookup('nothing happens: it is inserted', () {}, gives: 'Uuid');

      testLookup('⌃Space does not leave a list behind', () => completion.trigger(), gives: 'Uuid');

      testLookup(
        'a fold opens: it is inserted',
        () {
          document.editing.collapseChunk(0, 2);
          document.unfoldAll();
        },
        text: 'void a() {\n  x;\n}\n',
        gives: 'void a() {\n  x;\n}\nUuid',
      );

      testLookup(
        'the caret goes to another line: nothing is inserted',
        () => document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 3),
        text: 'foo\n',
        gives: 'foo\nUu',
      );

      testLookup(
        'the word grows: all of it is replaced, and no list is left behind',
        () => type('i'),
        text: 'x = ',
        gives: 'x = Uuid',
      );

      testLookup('something else is typed: nothing is inserted', () => type('i.'), gives: 'Uui.');

      testLookup(
        'a letter is deleted: nothing is inserted',
        () => document.editing.deleteBackward(),
        gives: 'U',
      );

      testLookup(
        'the word grows and the text elsewhere changes: nothing is inserted',
        () {
          type('i');
          applyTextEdits(document.editing, const <LspTextEdit>[
            LspTextEdit(
              range: LspRange(
                start: LspPosition(line: 0, character: 0),
                end: LspPosition(line: 0, character: 1),
              ),
              newText: 'b',
            ),
          ]);
        },
        text: 'a\n',
        gives: 'b\nUui',
      );

      testLookup('a new line: nothing is inserted', () => type('\n'), gives: 'Uu\n');
    });
  });

  group('an answer about another word', () {
    void answerLi(FakeAsync async) {
      type('li');
      wait(async, 50);
      answer(async, <DartCompletion>[item('LicenseEntry'), item('list')]);
      expect(labels(), <String>['LicenseEntry', 'list']);
    }

    testCompletion('is not shown after a dot, and Enter keeps the code', (async) {
      answerLi(async);

      for (final text in const <String>['.', 'e', 'n']) {
        type(text);
        expect(completion.open, isFalse);
        wait(async, 100);
        expect(completion.open, isFalse);
      }
      wait(async, 1000);
      accept(async);

      expect(document.editing.text, 'li.en');
      waiting.removeRange(0, waiting.length - 1);
      answer(async, <DartCompletion>[item('length'), item('end')]);
      expect(labels(), <String>['end', 'length']);
    });

    for (final text in const <String>['.', '.en', ' = li', '(li', '\nli', '; x.li']) {
      testCompletion('is not shown after ${text.replaceAll('\n', r'\n')} in one edit', (async) {
        answerLi(async);

        type(text);

        expect(completion.open, isFalse);
        accept(async);
        expect(document.editing.text, 'li$text');
      });
    }

    testCompletion('is not shown when the dot is deleted', (async) {
      type('li');
      type('.');
      wait(async, 50);
      answer(async, <DartCompletion>[item('link'), item('isEmpty')]);
      expect(completion.open, isTrue);

      document.editing.deleteBackward();

      expect(document.editing.text, 'li');
      expect(completion.open, isFalse);
    });

    testCompletion('is still narrowed while the word grows or shrinks', (async) {
      answerLi(async);
      type('s');
      expect(labels(), <String>['list']);
      document.editing.deleteBackward();
      expect(labels(), <String>['LicenseEntry', 'list']);
    }, text: 'x = ');
  });

  group('an edit that is not typing', () {
    /// [edit] with the caret after `row` neither opens a list nor asks; an open one [stays] or is
    /// closed.
    void testEdit(
      String description, {
      required String text,
      required void Function() edit,
      required String gives,
      required bool stays,
    }) {
      for (final open in const <bool>[false, true]) {
        testCompletion('$description, the list ${open ? 'open' : 'closed'}', (async) {
          if (open) {
            completion.trigger();
            wait(async, 300);
            expect(labels(), <String>['row', 'rowdy']);
          }
          final before = asked();

          edit();
          expect(completion.open, open && stays);
          wait(async, 1000);

          expect(document.editing.text, gives);
          expect(completion.open, open && stays);
          expect(asked(), before);
          if (completion.open) {
            accept(async);
            expect(document.editing.text, gives.replaceFirst('row', 'Row(children: [])'));
          }
        }, text: text);
      }
    }

    const block = 'void a() {\n  x;\n}\n';

    testEdit(
      'a fold above',
      text: '${block}row',
      edit: () => document.editing.collapseChunk(0, 2),
      gives: '${block}row',
      stays: true,
    );

    testEdit(
      'format edits above',
      text: 'a( );\nrow',
      edit: () => applyTextEdits(document.editing, const <LspTextEdit>[
        LspTextEdit(
          range: LspRange(
            start: LspPosition(line: 0, character: 2),
            end: LspPosition(line: 0, character: 3),
          ),
          newText: '',
        ),
      ]),
      gives: 'a();\nrow',
      stays: true,
    );

    testEdit(
      'format edits on the line of the caret',
      text: 'x=row',
      edit: () => applyTextEdits(document.editing, const <LspTextEdit>[
        LspTextEdit(
          range: LspRange(
            start: LspPosition(line: 0, character: 1),
            end: LspPosition(line: 0, character: 2),
          ),
          newText: ' = ',
        ),
      ]),
      gives: 'x = row',
      stays: false,
    );

    testEdit(
      'an edit above that moves the line of the caret',
      text: 'a();\nrow',
      edit: () => applyTextEdits(document.editing, const <LspTextEdit>[
        LspTextEdit(
          range: LspRange(
            start: LspPosition(line: 0, character: 0),
            end: LspPosition(line: 0, character: 0),
          ),
          newText: '\n',
        ),
      ]),
      gives: '\na();\nrow',
      stays: false,
    );

    testCompletion('a fold closes the options of the snippet it ends', (async) {
      insert(async, 'align');
      expect(completion.open, isTrue);

      document.editing.collapseChunk(0, 2);

      expect(completion.snippet, isNull);
      expect(completion.open, isFalse);
    }, text: block);

    testCompletion('format edits after the caret, or with a selection', (async) {
      const edits = <LspTextEdit>[
        LspTextEdit(
          range: LspRange(
            start: LspPosition(line: 0, character: 4),
            end: LspPosition(line: 0, character: 5),
          ),
          newText: '',
        ),
      ];
      for (final (from, to) in const <(int, int)>[(3, 3), (0, 3), (3, 0), (1, 3)]) {
        document.editing
          ..text = 'row( );'
          ..selection = CodeLineSelection(
            baseIndex: 0,
            baseOffset: from,
            extentIndex: 0,
            extentOffset: to,
          );
        applyTextEdits(document.editing, edits);
        wait(async, 1000);

        expect(document.editing.text, 'row();');
        expect(completion.open, isFalse);
      }
      expect(asked(), 0);
    });

    testCompletion('a caret past the end of its line, before and after', (async) {
      document.editing
        ..text = 'row'
        ..selection = const CodeLineSelection.collapsed(index: 0, offset: 24);
      final other = DartCompletionController(document: document, analysis: analysis);

      document.editing.selection = const CodeLineSelection(
        baseIndex: 0,
        baseOffset: 30,
        extentIndex: 0,
        extentOffset: 24,
      );

      expect(completion.open, isFalse);
      expect(other.open, isFalse);
      other.dispose();
    });

    testCompletion('opening a fold again', (async) {
      document.editing.collapseChunk(0, 2);
      document.unfoldAll();
      wait(async, 1000);

      expect(completion.open, isFalse);
      expect(asked(), 0);
    }, text: '${block}row');

    testCompletion('and typing after it is typing again', (async) {
      document.editing.collapseChunk(0, 2);
      type('d');
      wait(async, 300);

      expect(labels(), <String>['rowdy']);
      expect(asked(), 1);
    }, text: '${block}row');
  });

  group('a stop', () {
    testCompletion('with a mirror asks once for what is typed', (async) {
      insert(async, 'pair');
      expect(document.editing.selectedText, 'foo');

      type('Str');
      expect(document.editing.text, 'Str Str name');
      wait(async, 1000);

      expect(asked(), 1);
      answer(async, <DartCompletion>[item('String')]);
      expect(labels(), <String>['String']);
    });

    testCompletion('takes an entry: its mirror follows and Tab goes on', (async) {
      insert(async, 'pair');
      type('str');
      wait(async, 50);
      answer(async, <DartCompletion>[item('String')]);
      accept(async);

      expect(document.editing.text, 'String String name');
      expect(completion.nextStop(), isTrue);
      expect(document.editing.selectedText, 'name');
    });

    testCompletion('gives back what was typed in it and its mirror on undo', (async) {
      insert(async, 'pair');
      type('str');
      wait(async, 50);
      answer(async, <DartCompletion>[item('String')]);
      accept(async);

      document.editing.undo();
      expect(document.editing.text, 'str str name');
    });

    /// `StreamX`, which brings an import when it is resolved.
    void answerWithImport(
      FakeAsync async, {
      LspPosition at = const LspPosition(line: 0, character: 0),
    }) {
      const stream = DartCompletion(
        label: 'StreamX',
        kind: DartCompletionKind.classType,
        insertText: 'StreamX',
        data: 1,
      );
      analysis.onResolve = (item) => DartCompletion(
        label: item.label,
        kind: item.kind,
        insertText: item.insertText,
        additionalEdits: <LspTextEdit>[
          LspTextEdit(
            range: LspRange(start: at, end: at),
            newText: "import 'x.dart';\n",
          ),
        ],
      );
      answer(async, const <DartCompletion>[stream]);
      accept(async);
    }

    testCompletion('goes on after an entry with an import, all one undo step', (async) {
      insert(async, 'pair');
      type('Str');
      wait(async, 50);
      answerWithImport(async);

      expect(document.editing.text, "import 'x.dart';\nimport 'a.dart';\n\nStreamX StreamX name");
      expect(
        document.editing.selection,
        const CodeLineSelection.collapsed(index: 3, offset: 'StreamX'.length),
      );
      expect(completion.nextStop(), isTrue);
      expect(document.editing.selectedText, 'name');

      document.editing.undo();
      expect(document.editing.text, "import 'a.dart';\n\nStr Str name");
      document.editing.redo();
      expect(document.editing.text, "import 'x.dart';\nimport 'a.dart';\n\nStreamX StreamX name");
    }, text: "import 'a.dart';\n\n");

    testCompletion('goes on when the import is put right before the snippet', (async) {
      insert(async, 'pair');
      type('Str');
      wait(async, 50);
      answerWithImport(async);

      expect(document.editing.text, "import 'x.dart';\nStreamX StreamX name");
      type('Y');
      expect(document.editing.text, "import 'x.dart';\nStreamXY StreamXY name");
      expect(completion.nextStop(), isTrue);
      expect(document.editing.selectedText, 'name');
    });

    testCompletion('ends when an edit of the entry is inside the snippet', (async) {
      insert(async, 'pair');
      type('Str');
      wait(async, 50);
      answerWithImport(async, at: const LspPosition(line: 0, character: 6));

      expect(completion.snippet, isNull);
      expect(document.editing.text, contains('StreamX'));
    });

    testCompletion('with a mirror takes a snippet with stops: the mirror is completed first', (
      async,
    ) {
      snippets.library.value = SnippetLibrary(
        user: const <SnippetTemplate>[
          mirror,
          SnippetTemplate(
            prefixes: ['row'],
            description: 'A row',
            body: r'Row(a: ${1:x}, b: ${2:y})',
          ),
        ],
      );
      insert(async, 'pair');
      type('row');
      wait(async, 300);
      accept(async);

      expect(document.editing.text, 'Row(a: x, b: y) Row(a: x, b: y) name');
      expect(document.editing.selectedText, 'x');
      expect(document.editing.selection.startOffset, 'Row(a: '.length);
      type('z');
      expect(document.editing.text, 'Row(a: z, b: y) Row(a: x, b: y) name');
      expect(completion.nextStop(), isTrue);
      expect(document.editing.selectedText, 'y');

      document.editing.undo();
      expect(document.editing.text, 'Row(a: x, b: y) Row(a: x, b: y) name');
      document.editing.undo();
      expect(document.editing.text, 'row row name');
    });

    testCompletion('typed in its second place takes a snippet of two lines', (async) {
      snippets.library.value = SnippetLibrary(
        user: const <SnippetTemplate>[
          mirror,
          SnippetTemplate(prefixes: ['row'], description: 'A row', body: '\${1:x}(\n)\${2:y}'),
        ],
      );
      insert(async, 'pair');
      document.editing.selection = const CodeLineSelection(
        baseIndex: 0,
        baseOffset: 4,
        extentIndex: 0,
        extentOffset: 7,
      );
      type('row');
      expect(document.editing.text, 'row row name');
      wait(async, 300);
      accept(async);

      expect(document.editing.text, 'x(\n)y x(\n)y name');
      expect(
        document.editing.selection,
        const CodeLineSelection(baseIndex: 1, baseOffset: 3, extentIndex: 1, extentOffset: 4),
      );
    });

    for (final (key, move) in <(String, bool Function())>[
      ('Tab', () => completion.nextStop()),
      ('⇧Tab', () => completion.previousStop()),
    ]) {
      testCompletion('left with $key drops the request', (async) {
        insert(async, 'pair');
        if (key == '⇧Tab') completion.nextStop();
        type('Str');
        wait(async, 100);
        expect(asked(), 1);

        expect(move(), isTrue);
        // Both fit the text of the stop it goes to.
        answer(async, <DartCompletion>[item('nameOf'), item('fooBar')]);
        wait(async, 1000);

        expect(completion.open, isFalse);
        expect(asked(), 1);
      });
    }
  });

  group('a stop while the app changes the text', () {
    /// Another app writes [text] to the file.
    void changeOnDisk(FakeAsync async, String text) {
      files.put(path, text, notify: false);
      document.onDiskChange(FileChangeKind.modified).ignore();
      async.flushMicrotasks();
    }

    void insertBody(FakeAsync async, String body) {
      snippets.library.value = SnippetLibrary(
        user: <SnippetTemplate>[
          SnippetTemplate(prefixes: const ['mine'], description: 'Mine', body: body),
        ],
      );
      insert(async, 'mine');
    }

    testCompletion('a reload shows the file as it is and ends the snippet', (async) {
      insertBody(async, r'List<${1:dynamic}> ${2:listName} = <$1>[$0];');
      document.save().ignore();
      async.flushMicrotasks();
      expect(document.dirty, isFalse);

      const text = 'List<int> listName = <dynamic>[];';
      changeOnDisk(async, text);

      expect(document.editing.text, text);
      expect(document.dirty, isFalse);
      expect(completion.snippet, isNull);
      expect(completion.nextStop(), isFalse);
    });

    LspTextEdit insertAt(int character, String text) {
      final at = LspPosition(line: 0, character: character);
      return LspTextEdit(
        range: LspRange(start: at, end: at),
        newText: text,
      );
    }

    void format(FakeAsync async, List<LspTextEdit> edits) {
      analysis.onFormat = (_, _) => edits;
      formatDocument(document, analysis).ignore();
      async.flushMicrotasks();
    }

    testCompletion('formatting a stop leaves its mirrors alone, and Tab goes on', (async) {
      insertBody(async, r"f(${1:x}, '$1', '${1/(.*)/${1:/upcase}/}', ${2:name});");
      type('a+b');
      expect(document.editing.text, "f(a+b, 'a+b', 'X', name);");

      format(async, <LspTextEdit>[insertAt(3, ' '), insertAt(4, ' ')]);

      expect(document.editing.text, "f(a + b, 'a+b', 'X', name);");
      expect(completion.nextStop(), isTrue);
      expect(document.editing.text, "f(a + b, 'a+b', 'A + B', name);");
      expect(document.editing.selectedText, 'name');
    });

    testCompletion('formatting around the stops moves them', (async) {
      insertBody(async, r'g(${1:x},${2:name});');
      type('y');
      format(async, <LspTextEdit>[insertAt(0, '  '), insertAt(2, '\n    '), insertAt(4, ' ')]);
      expect(document.editing.text, '  g(\n    y, name);');

      type('z');
      expect(document.editing.text, '  g(\n    yz, name);');
      expect(completion.nextStop(), isTrue);
      expect(document.editing.selectedText, 'name');

      completion.previousStop();
      expect(document.editing.selectedText, 'yz');
    });

    testCompletion('formatting that runs across the edge of a stop ends the snippet', (async) {
      insertBody(async, r'g(${1:x}, ${2:name});');
      format(async, const <LspTextEdit>[
        LspTextEdit(
          range: LspRange(
            start: LspPosition(line: 0, character: 0),
            end: LspPosition(line: 0, character: 5),
          ),
          newText: 'g(\n  x,',
        ),
      ]);

      expect(document.editing.text, 'g(\n  x,name);');
      expect(completion.snippet, isNull);
    });
  });

  group('a stop with choices', () {
    const all = <String>['start', 'end', 'center', 'spaceBetween'];

    testCompletion('opens the list with all of them, the current one highlighted', (async) {
      insert(async, 'align');

      expect(labels(), all);
      expect(highlighted(), 'start');
      expect(document.editing.selectedText, 'start');
      wait(async, 1000);
      expect(labels(), all);
      expect(asked(), 0);
    });

    testCompletion('↓ Enter puts the next one in and closes the list, Tab goes on', (async) {
      insert(async, 'align');
      completion.move(1);
      accept(async);

      expect(document.editing.text, 'Main.end, name');
      expect(completion.open, isFalse);
      wait(async, 1000);
      expect(completion.open, isFalse);
      expect(asked(), 0);

      expect(completion.nextStop(), isTrue);
      expect(document.editing.selectedText, 'name');
      expect(completion.open, isFalse);
    });

    testCompletion('⇧Tab back to it opens the list on the one it has', (async) {
      insert(async, 'align');
      completion
        ..move(2)
        ..accept().ignore()
        ..nextStop()
        ..previousStop();

      expect(labels(), all);
      expect(highlighted(), 'center');
    });

    testCompletion('⇧Tab back to a text of the user opens nothing', (async) {
      insert(async, 'align');
      type('x');
      completion
        ..nextStop()
        ..previousStop();

      expect(document.editing.selectedText, 'x');
      expect(completion.open, isFalse);
    });

    testCompletion('typing narrows them and asks nothing', (async) {
      insert(async, 'align');
      type('c');
      type('e');

      expect(labels(), <String>['center']);
      wait(async, 1000);
      expect(asked(), 0);
      accept(async);
      expect(document.editing.text, 'Main.center, name');
    });

    testCompletion('an emptied stop has all of them, also at the start of a line', (async) {
      snippets.library.value = SnippetLibrary(
        user: const <SnippetTemplate>[
          SnippetTemplate(prefixes: ['late'], description: 'Late', body: r'${1|final,var|} x;'),
        ],
      );
      insert(async, 'late');
      document.editing.deleteBackward();

      expect(document.editing.text, ' x;');
      expect(labels(), <String>['final', 'var']);
    });

    testCompletion('anything else is typed as usual', (async) {
      insert(async, 'align');
      type('x');
      expect(completion.open, isFalse);
      wait(async, 50);
      expect(asked(), 1);

      answer(async, <DartCompletion>[item('xyz')]);
      expect(labels(), <String>['xyz']);
      accept(async);
      expect(document.editing.text, 'Main.xyz, name');
    });

    testCompletion('an entry of the server that is an option does not open them', (async) {
      insert(async, 'align');
      type('x');
      wait(async, 50);
      answer(async, const <DartCompletion>[
        DartCompletion(label: 'xEnd', kind: DartCompletionKind.variable, insertText: 'end'),
      ]);
      accept(async);

      expect(document.editing.text, 'Main.end, name');
      expect(completion.open, isFalse);
    });

    testCompletion('typing elsewhere in the snippet does not offer them', (async) {
      insert(async, 'align');
      completion.dismiss();
      document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 4);
      type('s');
      wait(async, 50);

      expect(document.editing.text, 'Mains.start, name');
      expect(completion.open, isFalse);
      expect(asked(), 1);
    });

    testCompletion('Esc closes them, ⌃Space opens them again', (async) {
      insert(async, 'align');
      completion.dismiss();
      expect(completion.open, isFalse);
      expect(completion.snippet, isNotNull);

      completion.trigger();
      expect(labels(), all);
      expect(asked(), 0);
    });

    testCompletion('moving the caret closes them', (async) {
      insert(async, 'align');
      document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 10);

      expect(completion.open, isFalse);
    });
  });

  group('the edits of an action', () {
    /// [text] in place of [from]–[to] on the first line.
    DartActionEdit edit(int from, int to, String text, {bool isSnippet = false}) => (
      edit: LspTextEdit(
        range: LspRange(
          start: LspPosition(line: 0, character: from),
          end: LspPosition(line: 0, character: to),
        ),
        newText: text,
      ),
      isSnippet: isSnippet,
    );

    testCompletion('Tab and ⇧Tab move between the places to fill in', (async) {
      completion.applyEdits(<DartActionEdit>[
        edit(0, 3, r'${1:widget}(${2:child}: row)', isSnippet: true),
      ]);
      expect(document.editing.text, 'widget(child: row)');
      expect(document.editing.selectedText, 'widget');

      type('Card');
      expect(completion.nextStop(), isTrue);
      expect(document.editing.selectedText, 'child');
      expect(completion.previousStop(), isTrue);
      expect(document.editing.selectedText, 'Card');
    }, text: 'row');

    testCompletion('the snippet being filled in ends, the new one takes Tab', (async) {
      insert(async, 'pair');
      final before = completion.snippet!;

      completion.applyEdits(<DartActionEdit>[edit(8, 12, r'f(${1:a}, ${2:b})', isSnippet: true)]);

      expect(document.editing.text, 'foo foo f(a, b)');
      expect(before.active, isFalse);
      type('x');
      expect(completion.nextStop(), isTrue);
      expect(document.editing.selectedText, 'b');
      expect(document.editing.text, 'foo foo f(x, b)');
    });

    testCompletion('without places to fill in the snippet ends too', (async) {
      insert(async, 'pair');

      completion.applyEdits(<DartActionEdit>[edit(0, 0, '/**/')]);

      expect(document.editing.text, '/**/foo foo name');
      expect(completion.snippet, isNull);
      expect(completion.nextStop(), isFalse);
    });

    testCompletion('no edits leave the text, the snippet and the list alone', (async) {
      insert(async, 'align');

      completion.applyEdits(const <DartActionEdit>[]);

      expect(document.editing.text, 'Main.start, name');
      expect(labels(), <String>['start', 'end', 'center', 'spaceBetween']);
      expect(completion.nextStop(), isTrue);
    });

    testCompletion('the open list closes and none opens', (async) {
      type('row');
      wait(async, 300);
      answer(async, <DartCompletion>[item('Row')]);
      expect(completion.open, isTrue);
      final before = asked();

      completion.applyEdits(<DartActionEdit>[edit(0, 3, 'rowd')]);

      expect(completion.open, isFalse);
      wait(async, 1000);
      expect(document.editing.text, 'rowd');
      expect(completion.open, isFalse);
      expect(asked(), before);
    });

    testCompletion('an answer on its way opens nothing', (async) {
      type('row');
      wait(async, 50);

      // The word at the caret and its line stay as they are.
      completion.applyEdits(<DartActionEdit>[edit(3, 3, r'$0;', isSnippet: true)]);
      expect(completion.asking, isFalse);
      answer(async, <DartCompletion>[item('Row')]);
      wait(async, 1000);

      expect(document.editing.text, 'row;');
      expect(completion.open, isFalse);
    });

    testCompletion('a move of the caret after them is not typing', (async) {
      completion.applyEdits(<DartActionEdit>[edit(3, 3, 'dy')]);
      expect(document.editing.text, 'rowdy');

      document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 4);
      wait(async, 1000);

      expect(completion.open, isFalse);
      expect(asked(), 0);
    }, text: 'row');

    testCompletion('a place with choices has its list', (async) {
      completion.applyEdits(<DartActionEdit>[
        edit(0, 0, r'f(${1|int,num,Object|} ${2:a});', isSnippet: true),
      ]);

      expect(labels(), <String>['int', 'num', 'Object']);
      completion.move(1);
      accept(async);
      expect(document.editing.text, 'f(num a);');
      expect(completion.nextStop(), isTrue);
      expect(document.editing.selectedText, 'a');
    });

    testCompletion('are known as edits of the app while the text changes, written out', (async) {
      final known = <List<LspTextEdit>?>[];
      var lines = document.editing.codeLines;
      document.editing.addListener(() {
        if (identical(lines, document.editing.codeLines)) return;
        lines = document.editing.codeLines;
        known.add(document.appEdits);
      });

      completion.applyEdits(<DartActionEdit>[
        edit(0, 0, r'$'),
        edit(0, 3, r'${1:f}(${2:row})', isSnippet: true),
      ]);

      expect(document.editing.text, r'$f(row)');
      expect(known, <List<LspTextEdit>>[
        <LspTextEdit>[edit(0, 0, r'$').edit, edit(0, 3, 'f(row)').edit],
      ]);
      expect(document.appEdits, isNull);
    }, text: 'row');
  });

  testCompletion('the setting off takes effect at the next letter, own snippets stay', (async) {
    type('ro');
    wait(async, 300);
    expect(labels(), <String>['rowdy', 'row']);

    builtinSnippets = false;
    expect(labels(), <String>['rowdy', 'row']);
    type('w');

    expect(labels(), <String>['rowdy']);
  });

  testCompletion('a new library takes effect at the next letter', (async) {
    snippets.library.value = SnippetLibrary(user: const <SnippetTemplate>[mine]);
    type('row');
    wait(async, 300);

    expect(labels(), <String>['rowdy']);
  });
}
