import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_rename.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_location.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_rename_controller.dart';
import 'package:flutter_code_agent/code_view/controller/dart_analysis_controller.dart';
import 'package:flutter_code_agent/code_view/data/disk_rest.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_code_agent/code_view/models/rename_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_dart_analysis_repository.dart';

void main() {
  const root = '/p';
  const path = '$root/lib/page.dart';
  const source = '''
class Page {
  Page();
  void build() {
    print('one');
  }
}
class Second {
  Second();
  final make = Page.new;
}
''';

  LspRange range(int line, int start, int end) => LspRange(
    start: LspPosition(line: line, character: start),
    end: LspPosition(line: line, character: end),
  );

  /// `build`, where the caret is.
  final build = range(2, 7, 12);
  final edit = DartProjectEdit(<String, List<LspTextEdit>>{
    path: <LspTextEdit>[LspTextEdit(range: build, newText: 'draw')],
  });
  final symbols = <DartSymbol>[
    DartSymbol(
      name: 'Page',
      kind: DartSymbolKind.classLike,
      range: LspRange(start: range(0, 0, 0).start, end: range(5, 0, 1).end),
      selectionRange: range(0, 6, 10),
      children: <DartSymbol>[
        DartSymbol(
          name: 'Page',
          kind: DartSymbolKind.constructor,
          range: range(1, 2, 9),
          selectionRange: range(1, 2, 6),
        ),
      ],
    ),
    DartSymbol(
      name: 'Second',
      kind: DartSymbolKind.classLike,
      range: LspRange(start: range(6, 0, 0).start, end: range(9, 0, 1).end),
      selectionRange: range(6, 6, 12),
    ),
  ];

  const dropped = (notice: null, message: null);

  /// What the analysis can be without a server, and what the code says then.
  const withoutServer = <(DartAnalysisStatus, CodeRenameNotice)>[
    (DartAnalysisStatus.idle(), CodeRenameNotice.starting),
    (DartAnalysisStatus.starting(), CodeRenameNotice.starting),
    (DartAnalysisStatus.unavailable(reason: 'x'), CodeRenameNotice.unavailable),
  ];

  late MemoryCodeFilesRepository files;
  late MemoryDartAnalysisRepository analysis;
  late CodeDocument document;
  late DiskRest disk;
  late CodeRenameController rename;
  var disposed = false;

  /// How often the controller told its listeners.
  late int told;

  void caretAt(int line, int offset) =>
      document.editing.selection = CodeLineSelection.collapsed(index: line, offset: offset);

  /// Makes [rename] for a [document] that is read from [path].
  Future<void> create({bool readOnly = false}) async {
    document = await CodeDocument.open(path, files: files, readOnly: readOnly);
    addTearDown(document.dispose);
    caretAt(2, 9);
    rename = DartAnalysisController(
      repository: analysis,
      root: root,
      disk: disk,
      textOf: (path) async {
        try {
          return (await files.read(path)).text;
        } on Exception {
          return null;
        }
      },
    ).renameFor(document);
    disposed = false;
    told = 0;
    rename.addListener(() => told++);
  }

  void disposeRename() {
    if (!disposed) rename.dispose();
    disposed = true;
  }

  setUp(() async {
    files = MemoryCodeFilesRepository(files: <String, String>{path: source});
    disk = DiskRest();
    analysis = MemoryDartAnalysisRepository()
      ..onPrepareRename = ((path, text, position) =>
          (target: (range: build, name: 'build'), message: null))
      ..onDefinition = ((path, text, position) => <LspLocation>[
        LspLocation(path: path, range: build),
      ])
      ..onRename = ((path, text, position, newName) => (edit: edit, message: null))
      ..onDocumentSymbols = (path, text) => symbols;
    await create();
  });
  tearDown(disposeRename);

  void expectClosed() {
    expect(rename.open, isFalse);
    expect(rename.range, isNull);
    expect(rename.name, isEmpty);
    expect(rename.searching, isFalse);
    expect(rename.error, isNull);
  }

  /// Everything that ends what is on its way.
  final ends = <String, FutureOr<void> Function()>{
    'an edit': () => document.editing.replaceSelection('x'),
    'an edit that is taken back': () {
      document.editing
        ..replaceSelection('x')
        ..undo();
    },
    'a caret move': () => caretAt(0, 1),
    'a change elsewhere, which leaves the caret': () =>
        document.editing.codeLines = CodeLines.fromText('$source// end'),
    "an agent's write to the file": () async {
      files.put(path, '// new\n$source', notify: false);
      await document.reloadFromDisk();
    },
    'dismiss': () => rename.dismiss(),
    'dispose': disposeRename,
  };

  group('show', () {
    test('opens the field over the name at the caret', () async {
      final asked = <(String, String, LspPosition)>[];
      analysis
        ..onPrepareRename = (path, text, position) {
          asked.add((path, text, position));
          return (target: (range: build, name: 'build'), message: null);
        }
        ..onDefinition = (path, text, position) {
          asked.add((path, text, position));
          return <LspLocation>[LspLocation(path: path, range: build)];
        };

      expect(await rename.show(), dropped);

      const caret = LspPosition(line: 2, character: 9);
      expect(asked, <Object>[(path, source, caret), (path, source, caret)]);
      expect((rename.open, rename.range, rename.name), (true, build, 'build'));
      expect((rename.searching, rename.error), (false, null));
      expect(told, 1);
    });

    test('asks in document lines below a fold', () async {
      document.editing.collapseChunk(2, 4);
      caretAt(document.editing.codeLines.length - 3, 10);
      LspPosition? asked;
      analysis.onPrepareRename = (path, text, position) {
        asked = position;
        return (target: null, message: null);
      };

      await rename.show();

      expect(asked, const LspPosition(line: 8, character: 10));
    });

    test('asks for the name and its declaration at the same time', () async {
      final start = Completer<DartRenameStart?>();
      var asked = false;
      analysis
        ..onPrepareRename = ((path, text, position) => start.future)
        ..onDefinition = (path, text, position) {
          asked = true;
          return const <LspLocation>[];
        };

      final shown = rename.show();
      await pumpEventQueue();
      expect(asked, isTrue);
      start.complete((target: null, message: null));
      await shown;
    });

    test('in a read-only file says so and asks nothing', () async {
      disposeRename();
      await create(readOnly: true);
      analysis.onPrepareRename = (path, text, position) => fail('asked');

      expect(await rename.show(), (notice: CodeRenameNotice.readOnly, message: null));
      expectClosed();
    });

    test('says that there is nothing', () async {
      analysis.onPrepareRename = null;

      expect(await rename.show(), (notice: CodeRenameNotice.nothing, message: null));
      expectClosed();
      expect(told, 0);
    });

    for (final (status, notice) in withoutServer) {
      test('gives $notice while the analysis is $status', () async {
        analysis
          ..onPrepareRename = null
          ..status.value = status;

        expect(await rename.show(), (notice: notice, message: null));
        expectClosed();
      });
    }

    test("gives the server's reason, whatever the search for the declaration says", () async {
      analysis
        ..onPrepareRename = ((path, text, position) => (target: null, message: 'In the SDK.'))
        ..onDefinition = (path, text, position) => null;

      expect(await rename.show(), (notice: null, message: 'In the SDK.'));
      expectClosed();
    });

    test('fails when either question did', () async {
      analysis.onDefinition = (path, text, position) => null;
      expect(await rename.show(), (notice: CodeRenameNotice.failed, message: null));

      analysis
        ..onDefinition = ((path, text, position) => const <LspLocation>[])
        ..onPrepareRename = (path, text, position) => null;
      expect(await rename.show(), (notice: CodeRenameNotice.failed, message: null));
      expectClosed();
    });

    test('refuses a name that is declared in a generated file', () async {
      analysis.onDefinition = (path, text, position) => <LspLocation>[
        LspLocation(path: '$root/lib/page.g.dart', range: build),
      ];

      expect(await rename.show(), (notice: CodeRenameNotice.generated, message: null));
      expectClosed();
    });

    test('a folder called generated above the project tells nothing', () async {
      disposeRename();
      rename = DartAnalysisController(
        repository: analysis,
        root: '/generated/app',
      ).renameFor(document);
      disposed = false;
      analysis.onDefinition = (path, text, position) => <LspLocation>[
        LspLocation(path: '/generated/app/lib/page.dart', range: build),
      ];

      expect(await rename.show(), dropped);
      expect(rename.open, isTrue);
    });

    test('says that there is nothing for a name declared outside the project', () async {
      // `super.key`: the server would rename it here only.
      analysis.onDefinition = (path, text, position) => <LspLocation>[
        LspLocation(path: '/sdk/framework.dart', range: build),
      ];

      expect(await rename.show(), (notice: CodeRenameNotice.nothing, message: null));
      expectClosed();
    });

    group('a name after super.', () {
      const wid = '$root/lib/wid.dart';
      const parameters = 'class Wid extends W {\n  const Wid(super.id, {super.key});\n}\n';

      LspRange rangeOf(String text, String marked) {
        final start = text.indexOf(marked.replaceAll(RegExp('[«»]'), '')) + marked.indexOf('«');
        final above = text.substring(0, start).split('\n');
        return range(
          above.length - 1,
          above.last.length,
          above.last.length + marked.indexOf('»') - marked.indexOf('«') - 1,
        );
      }

      /// What F2 says at [marked] in a file that reads [text].
      Future<CodeRenameNotice?> noticeAt(
        String text,
        String marked, {
        required LspLocation declaration,
      }) async {
        disposeRename();
        files.put(path, text, notify: false);
        await create();
        final name = rangeOf(text, marked);
        caretAt(name.start.line, name.start.character);
        analysis
          ..onPrepareRename = ((path, text, position) =>
              (target: (range: name, name: 'key'), message: null))
          ..onDefinition = (path, text, position) => <LspLocation>[declaration];
        return (await rename.show()).notice;
      }

      LspLocation declaredIn(String path, String text, String marked) =>
          LspLocation(path: path, range: rangeOf(text, marked));

      test('is nothing as a named parameter: the code would not compile', () async {
        // It leads to the parameter of the superclass.
        final base = declaredIn(wid, parameters, 'super.«id»');
        expect(
          await noticeAt(parameters, 'super.«key»', declaration: base),
          CodeRenameNotice.nothing,
        );
        expectClosed();
        expect(await noticeAt(parameters, 'super.«id»', declaration: base), isNull);
        expect(rename.open, isTrue);
      });

      test('nor is one that is declared as such a parameter, here or elsewhere', () async {
        const use = 'final a = Wid(1, key: k);\n';
        files.put(wid, parameters.replaceAll('\n', '\r\n'), notify: false);
        final declaration = declaredIn(wid, parameters, 'super.«key»');
        expect(await noticeAt(use, '«key»:', declaration: declaration), CodeRenameNotice.nothing);
        expect(
          await noticeAt(
            '$parameters$use',
            '«key»:',
            declaration: declaredIn(path, parameters, 'super.«key»'),
          ),
          CodeRenameNotice.nothing,
        );
      });

      test('nor one of this file whose text was not saved', () async {
        final shifted = LspLocation(path: path, range: rangeOf('\n$parameters', 'super.«key»'));
        disposeRename();
        files.put(path, '$parameters\nfinal a = Wid(1, key: k);\n', notify: false);
        await create();
        caretAt(0, 0);
        document.editing.replaceSelection('\n');
        analysis.onDefinition = (path, text, position) => <LspLocation>[shifted];
        expect((await rename.show()).notice, CodeRenameNotice.nothing);
      });

      test('is renamed when its file declares it otherwise or cannot be read', () async {
        const use = 'final a = Wid(1, key: k);\n';
        files.put(wid, 'class Wid {\n  Wid(int id, {this.key});\n}\n', notify: false);
        final declaration = declaredIn(wid, files.files[wid]!, 'this.«key»');
        expect(await noticeAt(use, '«key»:', declaration: declaration), isNull);

        files.put(wid, parameters, notify: false);
        final named = declaredIn(wid, parameters, 'super.«key»');
        files.notText.add(wid);
        expect(await noticeAt(use, '«key»:', declaration: named), isNull);
        files
          ..notText.clear()
          ..remove(wid, notify: false);
        expect(await noticeAt(use, '«key»:', declaration: named), isNull);
        expect(rename.open, isTrue);
      });

      test('is dropped by an edit while the other file is read', () async {
        final read = Completer<void>();
        files
          ..put(wid, parameters, notify: false)
          ..onRead = (path) => path == wid ? read.future : null;
        analysis.onDefinition = (path, text, position) => <LspLocation>[
          declaredIn(wid, parameters, 'super.«id»'),
        ];
        final shown = rename.show();
        await pumpEventQueue();
        document.editing.replaceSelection('x');
        read.complete();
        expect(await shown, dropped);
        expectClosed();
      });
    });

    test('again closes the field until the new answer', () async {
      await rename.show();
      final start = Completer<DartRenameStart?>();
      analysis.onPrepareRename = (path, text, position) => start.future;

      final shown = rename.show();
      expectClosed();
      start.complete((target: (range: build, name: 'build'), message: null));
      await shown;
      expect(rename.open, isTrue);
    });

    test('drops the answer to an older one', () async {
      final starts = <Completer<DartRenameStart?>>[];
      analysis.onPrepareRename = (path, text, position) {
        starts.add(Completer<DartRenameStart?>());
        return starts.last.future;
      };

      final older = rename.show();
      final newer = rename.show();
      starts.last.complete((target: (range: build, name: 'newer'), message: null));
      expect(await newer, dropped);
      starts.first.complete((target: null, message: 'Older.'));

      expect(await older, dropped);
      expect(rename.name, 'newer');
    });

    for (final MapEntry(key: name, value: end) in ends.entries) {
      test('is dropped by $name', () async {
        final start = Completer<DartRenameStart?>();
        analysis.onPrepareRename = (path, text, position) => start.future;

        final shown = rename.show();
        await end();
        start.complete((target: null, message: 'Late.'));

        expect(await shown, dropped);
        expectClosed();
        expect(told, 0);
      });

      test('has its field closed by $name', () async {
        await rename.show();
        await end();
        expectClosed();
      });
    }
  });

  group('a constructor without a name', () {
    /// The caret is on the constructor at [line], whose name is [name].
    void at(int line, String name) {
      caretAt(line, 4);
      analysis.onPrepareRename = (path, text, position) =>
          (target: (range: range(line, 2, 2 + name.length), name: ''), message: null);
    }

    for (final (line, symbol) in <(int, DartSymbol)>[(1, symbols[0]), (7, symbols[1])]) {
      test('stands for its class ${symbol.name}', () async {
        at(line, symbol.name);
        LspPosition? asked;
        analysis.onRename = (path, text, position, newName) {
          asked = position;
          return (edit: edit, message: null);
        };

        expect(await rename.show(), dropped);
        expect((rename.range, rename.name), (symbol.selectionRange, symbol.name));

        final found = (await rename.submit('Other'))!.found!;
        expect(asked, symbol.selectionRange.start);
        expect(found.oldName, symbol.name);
        expect(found.declaration, LspLocation(path: path, range: symbol.selectionRange));
      });
    }

    test('that is only named by new is not the class around the caret', () async {
      caretAt(8, 21);
      analysis.onPrepareRename = (path, text, position) =>
          (target: (range: range(8, 20, 23), name: ''), message: null);

      expect(await rename.show(), (notice: CodeRenameNotice.nothing, message: null));
      expectClosed();
    });

    test('gives nothing when the server knows no class there', () async {
      at(1, 'Page');
      analysis.onDocumentSymbols = null;

      expect(await rename.show(), (notice: CodeRenameNotice.nothing, message: null));
    });

    for (final MapEntry(key: name, value: end) in ends.entries) {
      test('is dropped by $name while its class is searched', () async {
        at(1, 'Page');
        final answer = Completer<List<DartSymbol>>();
        analysis.onDocumentSymbols = (path, text) => answer.future;

        final shown = rename.show();
        await pumpEventQueue();
        await end();
        answer.complete(symbols);

        expect(await shown, dropped);
        expectClosed();
      });
    }
  });

  group('without a field', () {
    void start(FakeAsync async, Completer<DartRenameStart?> answer) {
      analysis.onPrepareRename = (path, text, position) => answer.future;
      rename.show().ignore();
      async.flushMicrotasks();
    }

    test('is asking until the field opens, and searching after 300 ms', () {
      fakeAsync((async) {
        final answer = Completer<DartRenameStart?>();
        expect(rename.asking, isFalse);
        start(async, answer);
        expect((rename.asking, rename.searching, told), (true, false, 0));
        async.elapse(CodeRenameController.searchingAfter);
        expect((rename.asking, rename.searching, told), (true, true, 1));
        answer.complete((target: (range: build, name: 'build'), message: null));
        async.flushMicrotasks();
        expect((rename.open, rename.asking, rename.searching, told), (true, false, false, 2));
        async.elapse(CodeRenameController.searchingAfter);
        expect(rename.searching, isFalse);
      });
    });

    test('is not asking once there is nothing to rename', () {
      fakeAsync((async) {
        final answer = Completer<DartRenameStart?>();
        start(async, answer);
        async.elapse(CodeRenameController.searchingAfter);
        answer.complete((target: null, message: null));
        async.flushMicrotasks();
        expect((rename.asking, rename.searching, told), (false, false, 2));
        expect(async.pendingTimers, isEmpty);
      });
    });

    for (final MapEntry(key: name, value: end) in ends.entries) {
      test('is not asking after $name, though the answer is on its way', () async {
        final answer = Completer<DartRenameStart?>();
        analysis.onPrepareRename = (path, text, position) => answer.future;
        final shown = rename.show();
        expect(rename.asking, isTrue);
        await end();
        expect(rename.asking, isFalse);
        answer.complete(null);
        await shown;
        expect(rename.asking, isFalse);
      });

      test('nor while what was found is prepared', () async {
        await rename.show();
        final found = (await rename.submit('draw'))!.found!;
        final work = Completer<int>();
        final prepared = rename.prepare(found, (_) => work.future);
        expect(rename.asking, isTrue);
        await end();
        expect((rename.asking, rename.preparing), (false, false));
        work.complete(1);
        expect(await prepared, isNull);
        expect(rename.asking, isFalse);
      });
    }

    test('prepares what was found: asking and searching until it is, current after', () {
      fakeAsync((async) {
        rename.show().ignore();
        async.flushMicrotasks();
        CodeRenameFound? found;
        rename.submit('draw').then((answer) => found = answer!.found).ignore();
        async.flushMicrotasks();
        expect(rename.asking, isFalse);

        final work = Completer<int>();
        int? result;
        rename.prepare(found!, (_) => work.future).then((value) => result = value).ignore();
        expect((rename.asking, rename.preparing, rename.searching), (true, true, false));
        async.elapse(CodeRenameController.searchingAfter);
        expect((rename.asking, rename.searching), (true, true));
        work.complete(1);
        async.flushMicrotasks();
        expect((result, rename.asking, rename.searching), (1, false, false));
        expect(rename.preparing, isFalse);
        expect(found!.isCurrent(), isTrue);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a newer F2 is not ended by the work of the older one', () async {
      await rename.show();
      final found = (await rename.submit('draw'))!.found!;
      final work = Completer<int>();
      final prepared = rename.prepare(found, (_) => work.future);
      final answer = Completer<DartRenameStart?>();
      analysis.onPrepareRename = (path, text, position) => answer.future;
      final shown = rename.show();
      work.complete(1);
      expect(await prepared, isNull);
      expect((rename.asking, rename.preparing), (true, false));
      answer.complete(null);
      await shown;
    });
  });

  group('submit', () {
    test('gives what the server wants changed and closes the field', () async {
      (String, String, LspPosition, String)? asked;
      analysis.onRename = (path, text, position, newName) {
        asked = (path, text, position, newName);
        return (edit: edit, message: null);
      };
      await rename.show();

      final (:found, :notice) = (await rename.submit('  draw '))!;

      expect(asked, (path, source, const LspPosition(line: 2, character: 9), 'draw'));
      expect(notice, isNull);
      expect((found!.oldName, found.newName), ('build', 'draw'));
      expect(found.declaration, LspLocation(path: path, range: build));
      expect(found.edit, same(edit));
      expect(found.isCurrent(), isTrue);
      expectClosed();
    });

    test('takes the name itself for the declaration when the server knows none', () async {
      analysis.onDefinition = null;
      await rename.show();

      final found = (await rename.submit('draw'))!.found!;

      expect(found.declaration, LspLocation(path: path, range: build));
    });

    test('of the old name closes the field and asks nothing', () async {
      analysis.onRename = (path, text, position, newName) => fail('asked');
      await rename.show();

      expect(await rename.submit(' build '), isNull);
      expectClosed();
    });

    test('without a field does nothing', () async {
      analysis.onRename = (path, text, position, newName) => fail('asked');
      expect(await rename.submit('draw'), isNull);
      expect(told, 0);
    });

    test('leaves a refused name with its reason, which the next submit removes', () async {
      await rename.show();
      analysis.onRename = (path, text, position, newName) => (edit: null, message: 'Taken.');

      expect(await rename.submit('taken'), isNull);
      expect((rename.open, rename.error, rename.searching), (true, 'Taken.', false));
      expect(rename.name, 'build');

      final answer = Completer<DartRenameAnswer?>();
      analysis.onRename = (path, text, position, newName) => answer.future;
      final submitted = rename.submit('draw');
      expect((rename.open, rename.error), (true, null));
      answer.complete((edit: edit, message: null));
      expect((await submitted)!.found, isNotNull);
    });

    test('fails when the search did not finish', () async {
      await rename.show();
      analysis.onRename = (path, text, position, newName) => null;

      expect(await rename.submit('draw'), (found: null, notice: CodeRenameNotice.failed));
      expectClosed();
    });

    test('gives nothing for code the server cannot read, and for no edits', () async {
      for (final answer in <DartRenameAnswer>[
        (edit: null, message: null),
        (edit: const DartProjectEdit(<String, List<LspTextEdit>>{}), message: null),
        (
          edit: const DartProjectEdit(<String, List<LspTextEdit>>{path: <LspTextEdit>[]}),
          message: null,
        ),
      ]) {
        analysis.onRename = (path, text, position, newName) => answer;
        await rename.show();
        expect(await rename.submit('draw'), (found: null, notice: CodeRenameNotice.nothing));
        expectClosed();
      }
    });

    for (final (status, notice) in withoutServer) {
      test('gives $notice when the analysis is $status by then', () async {
        await rename.show();
        analysis
          ..onRename = null
          ..status.value = status;

        expect(await rename.submit('draw'), (found: null, notice: notice));
        expectClosed();
      });
    }

    test('does nothing while another one runs', () async {
      final answer = Completer<DartRenameAnswer?>();
      var asked = 0;
      analysis.onRename = (path, text, position, newName) {
        asked++;
        return answer.future;
      };
      await rename.show();

      final first = rename.submit('draw');
      expect(await rename.submit('paint'), isNull);
      expect(await rename.submit('build'), isNull);
      expect((rename.open, asked), (true, 1));

      answer.complete((edit: edit, message: null));
      expect((await first)!.found!.newName, 'draw');
    });

    test('is searching after 300 ms, not before', () {
      fakeAsync((async) {
        final answer = Completer<DartRenameAnswer?>();
        analysis.onRename = (path, text, position, newName) => answer.future;
        rename.show().ignore();
        async.flushMicrotasks();

        rename.submit('draw').ignore();
        async.elapse(const Duration(milliseconds: 299));
        expect(rename.searching, isFalse);
        async.elapse(const Duration(milliseconds: 1));
        expect((rename.open, rename.searching), (true, true));

        answer.complete((edit: null, message: 'Taken.'));
        async.flushMicrotasks();
        expect((rename.searching, rename.error), (false, 'Taken.'));
        async.elapse(const Duration(seconds: 1));
        expect(rename.searching, isFalse);
      });
    });

    test('is not searching any more once it was dismissed', () {
      fakeAsync((async) {
        analysis.onRename = (path, text, position, newName) =>
            Completer<DartRenameAnswer?>().future;
        rename.show().ignore();
        async.flushMicrotasks();
        rename.submit('draw').ignore();
        async.elapse(const Duration(milliseconds: 100));

        rename.dismiss();
        async.elapse(const Duration(seconds: 1));

        expectClosed();
      });
    });

    group('while the disk changes', () {
      const file = '$root/lib/other.dart';
      late List<Completer<DartRenameAnswer?>> searches;
      ({CodeRenameFound? found, CodeRenameNotice? notice})? given;

      setUp(() {
        given = null;
        searches = <Completer<DartRenameAnswer?>>[];
        analysis.onRename = (path, text, position, newName) {
          searches.add(Completer<DartRenameAnswer?>());
          return searches.last.future;
        };
      });

      /// Opens the field and submits a name.
      void submit(FakeAsync async) {
        rename.show().ignore();
        async.flushMicrotasks();
        rename.submit('draw').then((result) => given = result).ignore();
        async.flushMicrotasks();
      }

      void answer(FakeAsync async, [DartRenameAnswer? answer]) {
        searches.last.complete(answer ?? (edit: edit, message: null));
        async.flushMicrotasks();
      }

      test('asks at once when nothing changed lately', () {
        fakeAsync((async) {
          disk.changed(file);
          async.elapse(DiskRest.rest);
          submit(async);
          expect(searches, hasLength(1));
        });
      });

      test('asks once the disk rests, and is searching until then', () {
        fakeAsync((async) {
          disk.changed(file);
          submit(async);
          async.elapse(const Duration(milliseconds: 999));
          expect(searches, isEmpty);
          expect((rename.open, rename.searching), (true, true));

          async.elapse(const Duration(milliseconds: 1));
          expect(searches, hasLength(1));
          answer(async);
          expect(given!.found!.newName, 'draw');
        });
      });

      test('is dropped by dismiss before it asked', () {
        fakeAsync((async) {
          disk.changed(file);
          submit(async);
          rename.dismiss();
          async.elapse(const Duration(seconds: 20));
          expect((searches.length, given), (0, null));
          expectClosed();
        });
      });

      test('asks again when a file changed during the search', () {
        fakeAsync((async) {
          submit(async);
          disk.changed(file);
          // Of the project before, a reason as well.
          answer(async, (edit: null, message: 'Old.'));
          expect((given, rename.error, searches.length), (null, null, 1));

          async.elapse(DiskRest.rest);
          expect(searches, hasLength(2));
          answer(async);
          expect(given!.found, isNotNull);
          expectClosed();
        });
      });

      test('gives up after three searches', () {
        fakeAsync((async) {
          submit(async);
          for (var search = 1; search <= 3; search++) {
            expect((given, searches.length), (null, search));
            disk.changed(file);
            answer(async);
            async.elapse(DiskRest.rest);
          }
          expect(given, (found: null, notice: CodeRenameNotice.changed));
          expect(searches, hasLength(3));
          expectClosed();
        });
      });

      test('gives up when the disk does not rest', () {
        fakeAsync((async) {
          disk.changed(file);
          submit(async);
          for (var i = 0; i < 20; i++) {
            async.elapse(const Duration(milliseconds: 500));
            disk.changed(file);
          }
          expect(given, (found: null, notice: CodeRenameNotice.changed));
          expect(searches, isEmpty);
          expectClosed();
        });
      });

      test('asks again after a search that did not finish because of a change', () {
        fakeAsync((async) {
          submit(async);
          disk.changed(file);
          searches.last.complete(null);
          async.elapse(DiskRest.rest);
          expect((given, searches.length), (null, 2));

          // Nothing changed this time.
          searches.last.complete(null);
          async.flushMicrotasks();
          expect(given, (found: null, notice: CodeRenameNotice.failed));
        });
      });

      test('waits for the disk ten seconds in all, however long the searches take', () {
        fakeAsync((async) {
          /// Lets files change for [seconds] and then rest.
          void busy(int seconds) {
            for (var i = 0; i < seconds * 2; i++) {
              disk.changed(file);
              async.elapse(const Duration(milliseconds: 500));
            }
            async.elapse(const Duration(milliseconds: 500));
          }

          submit(async);
          async.elapse(const Duration(seconds: 30));
          answer(async, (edit: null, message: 'x'));
          expect(rename.error, 'x');

          disk.changed(file);
          rename.submit('draw').then((result) => given = result).ignore();
          busy(4);
          expect(searches, hasLength(2));
          async.elapse(const Duration(seconds: 20));
          disk.changed(file);
          answer(async);
          busy(4);
          expect((given, searches.length), (null, 3));
          disk.changed(file);
          answer(async);
          busy(2);
          expect(given, (found: null, notice: CodeRenameNotice.changed));
          expect(searches, hasLength(3));
        });
      });

      test('tells how often the disk had changed when it asked', () {
        fakeAsync((async) {
          disk.changed(file);
          async.elapse(DiskRest.rest);
          submit(async);
          answer(async);
          expect(given!.found!.diskChanges, 1);
        });
      });
    });

    for (final MapEntry(key: name, value: end) in ends.entries) {
      test('is dropped by $name', () async {
        final answer = Completer<DartRenameAnswer?>();
        analysis.onRename = (path, text, position, newName) => answer.future;
        await rename.show();

        final submitted = rename.submit('draw');
        await end();
        final before = told;
        answer.complete((edit: edit, message: null));

        expect(await submitted, isNull);
        expectClosed();
        expect(told, before);
      });

      test('gives a rename that $name makes stale', () async {
        await rename.show();
        final found = (await rename.submit('draw'))!.found!;
        await end();
        expect(found.isCurrent(), isFalse);
      });
    }

    test('gives a rename that a newer F2 makes stale', () async {
      await rename.show();
      final found = (await rename.submit('draw'))!.found!;
      await rename.show();
      expect(found.isCurrent(), isFalse);
    });

    test('is dropped when a listener edits the code as the field closes', () async {
      await rename.show();
      rename.addListener(() {
        if (!rename.open && document.editing.text == source) {
          document.editing.replaceSelection('x');
        }
      });

      expect(await rename.submit('draw'), isNull);
    });
  });
}
