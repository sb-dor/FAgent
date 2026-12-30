import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_diagnostic.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_symbol.dart';
import 'package:flutter_code_agent/code_view/controller/code_actions_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/dart_analysis_controller.dart';
import 'package:flutter_code_agent/code_view/models/dart_analysis_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_dart_analysis_repository.dart';

void main() {
  const path = '/p/lib/page.dart';
  const source = '''
class Page {
  void build() {
    print('🐶 one');
  }
}
final page = Page();
''';
  const dropped = (edits: <DartActionEdit>[], notice: null, message: null);

  late MemoryCodeFilesRepository files;
  late MemoryDartAnalysisRepository analysis;
  late CodeDocument document;
  late CodeActionsController actions;

  /// How often the controller told its listeners.
  late int told;

  DartWorkspaceEdit workspaceEdit(String text, {String file = path}) =>
      DartWorkspaceEdit.fromJson(<String, Object?>{
        'changes': <String, Object?>{
          'file://$file': <Object?>[
            <String, Object?>{
              'range': <String, Object?>{
                'start': <String, Object?>{'line': 0, 'character': 0},
                'end': <String, Object?>{'line': 0, 'character': 0},
              },
              'newText': text,
            },
          ],
        },
      })!;

  /// An action whose edit puts its title at the start of [file].
  DartCodeAction edit(
    String title, {
    DartActionGroup group = DartActionGroup.change,
    bool isIgnore = false,
    String file = path,
  }) => DartCodeAction(
    title: title,
    group: group,
    isIgnore: isIgnore,
    edit: workspaceEdit(title, file: file),
  );

  DartCodeAction refactoring(String title, String kind) => DartCodeAction(
    title: title,
    group: DartActionGroup.change,
    command: DartActionCommand('refactor.perform', <Object?>[kind, path, 1, 0, 0, null]),
  );

  const organize = DartCodeAction(
    title: 'Organize Imports',
    group: DartActionGroup.file,
    command: DartActionCommand('dart.edit.organizeImports', <Object?>[path]),
  );
  final extractWidget = refactoring('Extract Widget', 'EXTRACT_WIDGET');
  final wraps = <DartCodeAction>[
    edit('Wrap with Center'),
    edit('Wrap with Padding'),
    edit('Remove widget'),
  ];

  /// What the analysis can be when the server went away, and what the code says then.
  const withoutServer = <(DartAnalysisStatus, CodeActionsNotice)>[
    (DartAnalysisStatus.starting(), CodeActionsNotice.starting),
    (DartAnalysisStatus.unavailable(reason: 'x'), CodeActionsNotice.unavailable),
  ];

  List<String> titles() => <String>[for (final row in actions.rows) row.title];

  List<String> texts(CodeActionsOutcome outcome) => <String>[
    for (final change in outcome.edits) change.edit.newText,
  ];

  void answer(List<DartCodeAction>? list) =>
      analysis.onCodeActions = (path, text, range, forBulb) => list;

  setUp(() async {
    files = MemoryCodeFilesRepository(files: <String, String>{path: source});
    analysis = MemoryDartAnalysisRepository();
    document = await CodeDocument.open(path, files: files);
    addTearDown(document.dispose);
    document.editing.selection = const CodeLineSelection.collapsed(index: 2, offset: 6);
    actions = DartAnalysisController(repository: analysis).actionsFor(document);
    told = 0;
    actions.addListener(() => told++);
  });
  tearDown(() => actions.dispose());

  void expectClosed() {
    expect(actions.open, isFalse);
    expect(actions.searching, isFalse);
    expect(actions.rows, isEmpty);
    expect(actions.highlighted, 0);
    expect(actions.naming, isNull);
    expect(actions.suggestedName, isEmpty);
    expect(actions.nameError, isNull);
  }

  /// Everything that makes an answer on its way stale without a call of the controller.
  final changes = <String, FutureOr<void> Function()>{
    'an edit': () => document.editing.replaceSelection('x'),
    'a caret move': () =>
        document.editing.selection = const CodeLineSelection.collapsed(index: 0, offset: 1),
    'a change elsewhere, which leaves the caret': () =>
        document.editing.codeLines = CodeLines.fromText('$source// end'),
    'a fold': () => document.editing.collapseChunk(1, 3),
    "an agent's write to the file": () async {
      files.put(path, '// new\n$source', notify: false);
      await document.reloadFromDisk();
    },
  };

  group('show asks for', () {
    late (String, String, LspRange, bool) asked;

    setUp(() {
      analysis.onCodeActions = (path, text, range, forBulb) {
        asked = (path, text, range, forBulb);
        return wraps;
      };
    });

    Future<String> rangeOf(CodeLineSelection selection) async {
      document.editing.selection = selection;
      await actions.show();
      final range = asked.$3;
      return '${range.start}-${range.end}';
    }

    test('the caret as an empty range, with the text and every kind of action', () async {
      // The dog takes two code units.
      expect(await rangeOf(const CodeLineSelection.collapsed(index: 2, offset: 13)), '2:13-2:13');
      expect((asked.$1, asked.$2, asked.$4), (path, source, false));
    });

    test('a selection made backwards from its start to its end', () async {
      expect(
        await rangeOf(
          const CodeLineSelection(baseIndex: 2, baseOffset: 9, extentIndex: 2, extentOffset: 4),
        ),
        '2:4-2:9',
      );
      expect(
        await rangeOf(
          const CodeLineSelection(baseIndex: 5, baseOffset: 3, extentIndex: 1, extentOffset: 7),
        ),
        '1:7-5:3',
      );
    });

    test('a selection across a folded block in document lines', () async {
      document.editing.collapseChunk(1, 3);
      expect(document.editing.codeLines[4].text, startsWith('final page') as Object);

      expect(
        await rangeOf(
          const CodeLineSelection(baseIndex: 4, baseOffset: 5, extentIndex: 0, extentOffset: 2),
        ),
        '0:2-5:5',
      );
    });
  });

  group('the rows', () {
    test('are in the order of the groups, "Ignore …" last among the fixes', () async {
      answer(<DartCodeAction>[
        organize,
        edit('Wrap with Center'),
        edit('Ignore a', group: DartActionGroup.fix, isIgnore: true),
        edit('Import b', group: DartActionGroup.fix),
        extractWidget,
        edit('Import a', group: DartActionGroup.fix),
      ]);

      expect(await actions.show(), isNull);

      expect(titles(), <String>[
        'Import b',
        'Import a',
        'Ignore a',
        'Wrap with Center',
        'Extract Widget',
        'Organize Imports',
      ]);
      expect(actions.open, isTrue);
      expect(actions.searching, isFalse);
      expect(actions.highlighted, 0);
      expect(told, 1);
    });

    test('leave out an action that changes another file', () async {
      answer(<DartCodeAction>[edit('Move to file', file: '/p/lib/other.dart'), ...wraps]);

      await actions.show();

      expect(titles(), <String>['Wrap with Center', 'Wrap with Padding', 'Remove widget']);
    });
  });

  group('an answer without rows', () {
    for (final (status, notice) in const <(DartAnalysisStatus, CodeActionsNotice)>[
      (DartAnalysisStatus.ready(), CodeActionsNotice.nothing),
      (DartAnalysisStatus.analyzing(), CodeActionsNotice.nothing),
      (DartAnalysisStatus.idle(), CodeActionsNotice.starting),
      (DartAnalysisStatus.starting(), CodeActionsNotice.starting),
      (DartAnalysisStatus.unavailable(reason: 'x'), CodeActionsNotice.unavailable),
    ]) {
      test('gives $notice while the analysis is $status', () async {
        analysis.status.value = status;

        expect(await actions.show(), notice);

        expectClosed();
        expect(told, 0);
      });
    }

    test('gives nothing when every action changes another file', () async {
      answer(<DartCodeAction>[edit('Move to file', file: '/p/lib/other.dart')]);

      expect(await actions.show(), CodeActionsNotice.nothing);
      expectClosed();
    });

    test('gives failed when the search did not finish', () async {
      answer(null);

      expect(await actions.show(), CodeActionsNotice.failed);
      expectClosed();
    });

    test('gives failed also once it says "Searching…"', () {
      fakeAsync((async) {
        CodeActionsNotice? given;
        final slow = Completer<List<DartCodeAction>?>();
        analysis.onCodeActions = (path, text, range, forBulb) => slow.future;
        actions.show().then((notice) => given = notice).ignore();
        async.elapse(CodeActionsController.searchingAfter);
        expect(actions.searching, isTrue);
        slow.complete(null);
        async.flushMicrotasks();
        expect(given, CodeActionsNotice.failed);
        expectClosed();
      });
    });
  });

  group('asking', () {
    test('is on while the rows are on their way and the menu is closed', () {
      fakeAsync((async) {
        final slow = Completer<List<DartCodeAction>?>();
        analysis.onCodeActions = (path, text, range, forBulb) => slow.future;
        expect(actions.asking, isFalse);

        actions.show().ignore();
        expect(actions.asking, isTrue);
        async.elapse(CodeActionsController.searchingAfter);
        expect(actions.asking, isFalse, reason: 'the menu is open');

        slow.complete(wraps);
        async.flushMicrotasks();
        expect(actions.asking, isFalse);
      });
    });

    test('ends with an answer without rows, dismiss and an edit', () async {
      await actions.show();
      expect(actions.asking, isFalse);

      analysis.onCodeActions = (path, text, range, forBulb) =>
          Completer<List<DartCodeAction>?>().future;
      actions.show().ignore();
      actions.dismiss();
      expect(actions.asking, isFalse);

      actions.show().ignore();
      document.editing.replaceSelection('x');
      expect(actions.asking, isFalse);
    });

    test('is on while a command is on its way', () async {
      final result = Completer<DartActionResult?>();
      analysis.onPerform = (path, text, command) => result.future;
      answer(const <DartCodeAction>[organize]);
      await actions.show();

      final outcome = actions.choose();
      expect(actions.asking, isTrue);
      result.complete((edit: workspaceEdit('sorted'), message: null));
      await outcome;
      expect(actions.asking, isFalse);
    });
  });

  group('a listener that edits when the menu closes', () {
    setUp(() {
      actions.addListener(() {
        if (!actions.open && document.editing.text == source) {
          document.editing.replaceSelection('x');
        }
      });
    });

    test('gets no edits of a row for the text before', () async {
      answer(wraps);
      await actions.show();

      expect(await actions.choose(), dropped);
      expect(document.editing.text, isNot(source));
    });

    test('has the command not performed', () async {
      var performed = 0;
      analysis.onPerform = (path, text, command) {
        performed++;
        return (edit: workspaceEdit('sorted'), message: null);
      };
      answer(const <DartCodeAction>[organize]);
      await actions.show();

      expect(await actions.choose(), dropped);
      expect(performed, 0);
      expect(actions.asking, isFalse);
    });

    test('gets no edits of a name for the text before', () async {
      analysis.onPerform = (path, text, command) =>
          (edit: workspaceEdit('extracted'), message: null);
      answer(<DartCodeAction>[extractWidget]);
      await actions.show();
      await actions.choose();

      expect(await actions.submitName('Header'), dropped);
      expect(document.editing.text, isNot(source));
    });
  });

  group('a slow answer', () {
    late Completer<List<DartCodeAction>?> slow;

    setUp(() {
      slow = Completer<List<DartCodeAction>?>();
      analysis.onCodeActions = (path, text, range, forBulb) => slow.future;
    });

    /// A future answers in the zone that made it, so [slow] has to be made in this one.
    void inFakeTime(void Function(FakeAsync async) body) => fakeAsync((async) {
      slow = Completer<List<DartCodeAction>?>();
      body(async);
    });

    test('opens the menu after 300 ms, not before, and fills it', () {
      inFakeTime((async) {
        actions.show().ignore();
        async.elapse(const Duration(milliseconds: 299));
        expect(actions.open, isFalse);
        expect(told, 0);

        async.elapse(const Duration(milliseconds: 1));
        expect(actions.open, isTrue);
        expect(actions.searching, isTrue);
        expect(actions.rows, isEmpty);
        expect(told, 1);

        slow.complete(wraps);
        async.flushMicrotasks();
        expect(actions.open, isTrue);
        expect(actions.searching, isFalse);
        expect(actions.rows, hasLength(3));
        expect(told, 2);
      });
    });

    test('is filtered by what was typed meanwhile', () {
      inFakeTime((async) {
        actions.show().ignore();
        async.elapse(CodeActionsController.searchingAfter);

        actions.filter('pad');
        slow.complete(wraps);
        async.flushMicrotasks();

        expect(titles(), <String>['Wrap with Padding']);
      });
    });

    for (final (name, list, notice) in const <(String, List<DartCodeAction>?, CodeActionsNotice)>[
      ('nothing', <DartCodeAction>[], CodeActionsNotice.nothing),
      ('a failure', null, CodeActionsNotice.failed),
    ]) {
      test('that is $name closes the menu', () {
        inFakeTime((async) {
          CodeActionsNotice? given;
          actions.show().then((notice) => given = notice).ignore();
          async.elapse(CodeActionsController.searchingAfter);
          expect(actions.open, isTrue);

          slow.complete(list);
          async.flushMicrotasks();

          expect(given, notice);
          expectClosed();
        });
      });
    }

    test('before 300 ms leaves no "Searching…" behind', () {
      inFakeTime((async) {
        actions.show().ignore();
        slow.complete(wraps);
        async.elapse(const Duration(seconds: 1));

        expect(actions.searching, isFalse);
        expect(told, 1);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('is dropped by dismiss, and the menu does not open', () {
      inFakeTime((async) {
        CodeActionsNotice? given = CodeActionsNotice.nothing;
        actions.show().then((notice) => given = notice).ignore();
        actions.dismiss();
        async.elapse(const Duration(seconds: 1));
        expect(actions.open, isFalse);

        slow.complete(null);
        async.flushMicrotasks();

        expect(given, isNull);
        expectClosed();
        expect(told, 0);
      });
    });

    test('is dropped by a second show', () {
      inFakeTime((async) {
        final first = slow;
        CodeActionsNotice? given = CodeActionsNotice.nothing;
        actions.show().then((notice) => given = notice).ignore();
        async.elapse(const Duration(milliseconds: 200));
        slow = Completer<List<DartCodeAction>?>();
        actions.show().ignore();

        first.complete(null);
        async.elapse(const Duration(milliseconds: 299));
        expect(given, isNull);
        expect(actions.open, isFalse);

        async.elapse(const Duration(milliseconds: 1));
        expect(actions.searching, isTrue);
        slow.complete(wraps);
        async.flushMicrotasks();
        expect(actions.rows, hasLength(3));
      });
    });

    test('is dropped by dispose', () async {
      final shown = actions.show();
      actions.dispose();
      slow.complete(wraps);

      expect(await shown, isNull);
      expect(told, 0);
      // For tearDown.
      actions = CodeActionsController(document: document, analysis: analysis);
    });

    for (final MapEntry(key: name, value: make) in changes.entries) {
      test('is dropped by $name', () async {
        final shown = actions.show();
        await make();
        slow.complete(null);

        expect(await shown, isNull);
        expectClosed();
      });
    }

    test('that is searching closes with an edit', () {
      inFakeTime((async) {
        actions.show().ignore();
        async.elapse(CodeActionsController.searchingAfter);

        document.editing.replaceSelection('x');

        expectClosed();
        expect(told, 2);
      });
    });
  });

  group('the open menu', () {
    setUp(() async {
      answer(wraps);
      await actions.show();
      told = 0;
    });

    test('keeps the rows whose title has every part of the filter, in any case', () {
      for (final (query, left) in const <(String, List<String>)>[
        ('PAD', <String>['Wrap with Padding']),
        (' ing  wrap ', <String>['Wrap with Padding']),
        ('w', <String>['Wrap with Center', 'Wrap with Padding', 'Remove widget']),
        ('pad center', <String>[]),
        ('', <String>['Wrap with Center', 'Wrap with Padding', 'Remove widget']),
      ]) {
        actions.filter(query);
        expect(titles(), left, reason: query);
        expect(actions.open, isTrue);
      }
    });

    test('highlights the first row once a filter changes the rows', () {
      actions
        ..move(1)
        ..filter('w');
      expect(actions.highlighted, 1, reason: 'the rows are the same');

      actions.filter('wrap');

      expect(actions.highlighted, 0);
      expect(told, 2);
    });

    test('moves around the ends', () {
      actions.move(-1);
      expect(actions.highlighted, 2);
      actions.move(1);
      expect(actions.highlighted, 0);
      expect(told, 2);
    });

    test('without rows moves and chooses nothing, and stays', () async {
      actions
        ..filter('nothing like it')
        ..move(1);

      expect(actions.highlighted, 0);
      expect(await actions.choose(), dropped);
      expect(actions.open, isTrue);
    });

    test('closes with dismiss, told once', () {
      actions
        ..dismiss()
        ..dismiss();

      expectClosed();
      expect(told, 1);
    });

    test('opens again without the old filter and highlight', () async {
      actions
        ..filter('wrap')
        ..move(1);

      await actions.show();

      expect(titles(), hasLength(3));
      expect(actions.highlighted, 0);
    });

    test('stays for a notification that changes neither text nor selection', () {
      document.editing
        ..composing = const TextRange(start: 0, end: 2)
        ..forceRepaint();

      expect(actions.open, isTrue);
      expect(told, 0);
    });

    for (final MapEntry(key: name, value: make) in changes.entries) {
      test('closes with $name, and a late choice changes nothing', () async {
        await make();

        expectClosed();
        expect(await actions.choose(), dropped);
        expect(await actions.choose(1), dropped);
      });
    }

    test('gives no edits to who hears of the edit first', () async {
      Future<CodeActionsOutcome>? outcome;
      // The document tells of its unsaved text before the menu is closed.
      document.addListener(() => outcome = actions.choose());

      document.editing.replaceSelection('x');

      expect(await outcome, dropped);
    });

    test('closes with an undo and a redo', () async {
      document.editing.replaceSelection('x');
      for (final step in <void Function()>[document.editing.undo, document.editing.redo]) {
        await actions.show();
        expect(actions.open, isTrue);
        step();
        expectClosed();
      }
    });
  });

  group('a choice of an edit', () {
    setUp(() async {
      answer(wraps);
      await actions.show();
    });

    test('gives the edits of the highlighted row and closes the menu', () async {
      actions
        ..filter('wrap')
        ..move(1);

      final outcome = await actions.choose();

      expect(texts(outcome), <String>['Wrap with Padding']);
      expect((outcome.notice, outcome.message), (null, null));
      expectClosed();
    });

    test('gives the edits of the row it names', () async {
      expect(texts(await actions.choose(2)), <String>['Remove widget']);
    });

    test('of a row that is not there gives nothing and stays open', () async {
      expect(await actions.choose(3), dropped);
      expect(actions.open, isTrue);
    });
  });

  group('a choice of a command', () {
    late Completer<DartActionResult?> result;
    late List<(String, String, DartActionCommand)> performed;

    setUp(() async {
      result = Completer<DartActionResult?>();
      performed = <(String, String, DartActionCommand)>[];
      analysis.onPerform = (path, text, command) {
        performed.add((path, text, command));
        return result.future;
      };
      answer(const <DartCodeAction>[organize]);
      await actions.show();
    });

    test('closes the menu first, then performs it and gives its edits', () async {
      final outcome = actions.choose();
      expectClosed();
      expect(performed, <Object?>[(path, source, organize.command)]);

      result.complete((edit: workspaceEdit('sorted'), message: null));

      expect(texts(await outcome), <String>['sorted']);
    });

    for (final (name, given, notice, message)
        in <(String, DartActionResult?, CodeActionsNotice?, String?)>[
          ('a failure', null, CodeActionsNotice.failed, null),
          ('nothing', (edit: null, message: null), CodeActionsNotice.nothing, null),
          (
            'an edit without changes',
            (
              edit: DartWorkspaceEdit.fromJson(const {'changes': <String, Object?>{}}),
              message: null,
            ),
            CodeActionsNotice.nothing,
            null,
          ),
          (
            'another file',
            (edit: workspaceEdit('x', file: '/p/lib/other.dart'), message: null),
            CodeActionsNotice.otherFiles,
            null,
          ),
          ('a reason', (edit: null, message: 'No.'), null, 'No.'),
        ]) {
      test('that answers with $name', () async {
        final outcome = actions.choose();
        result.complete(given);

        final (edits: edits, notice: actual, message: reason) = await outcome;
        expect((edits.length, actual, reason), (0, notice, message));
      });
    }

    for (final (status, notice) in withoutServer) {
      test('gives $notice when the analysis became $status', () async {
        analysis.status.value = status;
        final outcome = actions.choose();
        result.complete((edit: null, message: null));

        final (:edits, notice: actual, :message) = await outcome;
        expect((edits.length, actual, message), (0, notice, null));
      });
    }

    for (final MapEntry(key: name, value: make) in <String, FutureOr<void> Function()>{
      ...changes,
      'dismiss': () => actions.dismiss(),
      'a new show': () => actions.show().ignore(),
    }.entries) {
      test('is dropped by $name before the answer', () async {
        final outcome = actions.choose();
        await make();
        result.complete((edit: workspaceEdit('sorted'), message: 'late'));

        expect(await outcome, dropped);
      });
    }

    test('is dropped by dispose', () async {
      final outcome = actions.choose();
      actions.dispose();
      result.complete((edit: workspaceEdit('sorted'), message: null));

      expect(await outcome, dropped);
      // For tearDown.
      actions = CodeActionsController(document: document, analysis: analysis);
    });
  });

  group('a name for', () {
    late List<DartActionCommand> performed;
    late FutureOr<DartActionResult?> result;

    setUp(() {
      performed = <DartActionCommand>[];
      result = (edit: workspaceEdit('extracted'), message: null);
      analysis
        ..onPerform = (path, text, command) {
          performed.add(command);
          return result;
        }
        ..onDocumentSymbols = (path, text) => const <DartSymbol>[
          DartSymbol(
            name: 'Page',
            kind: DartSymbolKind.classLike,
            range: LspRange(
              start: LspPosition(line: 0, character: 0),
              end: LspPosition(line: 4, character: 1),
            ),
            selectionRange: LspRange(
              start: LspPosition(line: 0, character: 6),
              end: LspPosition(line: 0, character: 10),
            ),
            children: <DartSymbol>[
              DartSymbol(
                name: 'build',
                kind: DartSymbolKind.other,
                range: LspRange(
                  start: LspPosition(line: 1, character: 2),
                  end: LspPosition(line: 3, character: 3),
                ),
                selectionRange: LspRange(
                  start: LspPosition(line: 1, character: 7),
                  end: LspPosition(line: 1, character: 12),
                ),
              ),
            ],
          ),
        ];
    });

    Future<void> ask([DartCodeAction? action]) async {
      answer(<DartCodeAction>[action ?? extractWidget, ...wraps]);
      await actions.show();
      expect(await actions.choose(), dropped);
      expect(performed, isEmpty);
      told = 0;
    }

    Object? nameSent() => (performed.single.arguments.last as Map?)?['name'];

    for (final (kind, extraction, name) in const <(String, DartExtraction, String)>[
      ('EXTRACT_WIDGET', DartExtraction.widget, 'NewWidget'),
      ('EXTRACT_METHOD', DartExtraction.method, 'newMethod'),
      ('EXTRACT_LOCAL_VARIABLE', DartExtraction.localVariable, 'value'),
    ]) {
      test('$kind is asked in the menu, $name suggested', () async {
        await ask(refactoring('Extract', kind));

        expect(actions.open, isTrue);
        expect(actions.naming, extraction);
        expect(actions.suggestedName, name);
        expect(actions.nameError, isNull);
      });
    }

    test('a widget is trimmed and sent, and the menu closes with the edits', () async {
      await ask();

      final outcome = await actions.submitName('  Header ');

      expect(nameSent(), 'Header');
      expect(performed.single.arguments.take(5), <Object?>['EXTRACT_WIDGET', path, 1, 0, 0]);
      expect(texts(outcome), <String>['extracted']);
      expectClosed();
      expect(told, 1);
    });

    test('a widget that the file has already is taken', () async {
      await ask();

      expect(await actions.submitName(' Page '), dropped);

      expect(actions.nameError, (message: null, taken: 'Page'));
      expect(actions.open, isTrue);
      expect(actions.naming, DartExtraction.widget);
      expect(performed, isEmpty);
      expect(told, 1);
    });

    test('a widget may be that of a member', () async {
      await ask();

      expect(texts(await actions.submitName('build')), <String>['extracted']);
    });

    test('a widget is sent when the names of the file are not known', () async {
      analysis.onDocumentSymbols = null;
      await ask();

      expect(texts(await actions.submitName('Page')), <String>['extracted']);
    });

    test('a method is left to the server', () async {
      await ask(refactoring('Extract Method', 'EXTRACT_METHOD'));

      await actions.submitName('Page');

      expect(nameSent(), 'Page');
    });

    test('a widget without letters is left to the server', () async {
      result = (edit: null, message: 'Class name must not be empty.');
      const nowhere = LspRange(
        start: LspPosition(line: 0, character: 0),
        end: LspPosition(line: 0, character: 0),
      );
      // A class whose name is not typed yet.
      analysis.onDocumentSymbols = (path, text) => const <DartSymbol>[
        DartSymbol(
          name: '',
          kind: DartSymbolKind.classLike,
          range: nowhere,
          selectionRange: nowhere,
        ),
      ];
      await ask();

      await actions.submitName('  ');

      expect(nameSent(), '');
      expect(actions.nameError?.message, 'Class name must not be empty.');
    });

    test('a widget that the server refuses keeps the field, and the next answer counts', () async {
      result = (edit: null, message: 'No spaces.');
      await ask();

      expect(await actions.submitName('A b'), dropped);
      expect(actions.nameError, (message: 'No spaces.', taken: null));
      expect(actions.naming, DartExtraction.widget);
      expect(actions.open, isTrue);

      await actions.submitName('Page');
      expect(actions.nameError, (message: null, taken: 'Page'));

      result = (edit: workspaceEdit('extracted'), message: null);
      expect(texts(await actions.submitName('Header')), <String>['extracted']);
      expectClosed();
    });

    for (final (name, given, notice) in <(String, DartActionResult?, CodeActionsNotice)>[
      ('a failure', null, CodeActionsNotice.failed),
      ('nothing', (edit: null, message: null), CodeActionsNotice.nothing),
      (
        'another file',
        (edit: workspaceEdit('x', file: '/p/lib/other.dart'), message: null),
        CodeActionsNotice.otherFiles,
      ),
    ]) {
      test('a widget that is answered with $name closes the menu', () async {
        result = given;
        await ask();

        final outcome = await actions.submitName('Header');

        expect((outcome.edits.length, outcome.notice, outcome.message), (0, notice, null));
        expectClosed();
      });
    }

    for (final (status, notice) in withoutServer) {
      test('a widget gives $notice when the analysis became $status', () async {
        result = (edit: null, message: null);
        await ask();
        analysis.status.value = status;

        final outcome = await actions.submitName('Header');

        expect((outcome.edits.length, outcome.notice, outcome.message), (0, notice, null));
        expectClosed();
      });
    }

    test('nothing does nothing', () async {
      expect(await actions.submitName('Header'), dropped);
      answer(<DartCodeAction>[extractWidget]);
      await actions.show();
      expect(await actions.submitName('Header'), dropped);

      expect(performed, isEmpty);
      expect(actions.open, isTrue);
    });

    test('a widget leaves the rows alone while it is asked', () async {
      await ask();

      actions
        ..move(1)
        ..filter('pad');

      expect(actions.highlighted, 0);
      expect(await actions.choose(1), dropped);
      expect(actions.naming, DartExtraction.widget);
      expect(actions.rows, hasLength(4));
      expect(told, 0);
    });

    test('a widget is checked once at a time', () async {
      final slow = Completer<DartActionResult?>();
      result = slow.future;
      await ask();

      final first = actions.submitName('Header');
      expect(await actions.submitName('Footer'), dropped);
      slow.complete((edit: null, message: 'No.'));
      await first;
      expect(nameSent(), 'Header');

      performed.clear();
      result = (edit: workspaceEdit('extracted'), message: null);
      expect(texts(await actions.submitName('Footer')), <String>['extracted']);
    });

    for (final MapEntry(key: name, value: make) in <String, FutureOr<void> Function()>{
      ...changes,
      'dismiss': () => actions.dismiss(),
      'a new show': () => actions.show().ignore(),
    }.entries) {
      test('a widget is dropped by $name before the answer', () async {
        final slow = Completer<DartActionResult?>();
        result = slow.future;
        await ask();
        final outcome = actions.submitName('Header');
        await pumpEventQueue();
        expect(performed, hasLength(1));

        await make();
        slow.complete((edit: workspaceEdit('extracted'), message: 'late'));

        expect(await outcome, dropped);
        expect(actions.naming, isNull);
        expect(actions.nameError, isNull);
      });

      test('a widget is dropped by $name before the names of the file', () async {
        final slow = Completer<List<DartSymbol>>();
        analysis.onDocumentSymbols = (path, text) => slow.future;
        await ask();
        final outcome = actions.submitName('Header');

        await make();
        slow.complete(const <DartSymbol>[]);

        expect(await outcome, dropped);
        expect(performed, isEmpty);
      });
    }

    test('a widget is dropped by dispose before the names of the file', () async {
      final slow = Completer<List<DartSymbol>>();
      analysis.onDocumentSymbols = (path, text) => slow.future;
      await ask();
      final outcome = actions.submitName('Header');

      actions.dispose();
      slow.complete(const <DartSymbol>[]);

      expect(await outcome, dropped);
      expect(performed, isEmpty);
      // For tearDown.
      actions = CodeActionsController(document: document, analysis: analysis);
    });

    for (final (name, given) in <(String, DartActionResult)>[
      ('edits', (edit: workspaceEdit('extracted'), message: null)),
      ('a reason', (edit: null, message: 'No.')),
    ]) {
      test('a widget is dropped by dispose before the answer with $name', () async {
        final slow = Completer<DartActionResult?>();
        result = slow.future;
        await ask();
        final outcome = actions.submitName('Header');
        await pumpEventQueue();
        expect(performed, hasLength(1));

        actions.dispose();
        slow.complete(given);

        expect(await outcome, dropped);
        // For tearDown.
        actions = CodeActionsController(document: document, analysis: analysis);
      });
    }

    test('a widget dropped in the middle leaves the next one free', () async {
      final slow = Completer<DartActionResult?>();
      result = slow.future;
      await ask();
      final first = actions.submitName('Header');
      await pumpEventQueue();
      actions.dismiss();
      performed.clear();

      result = (edit: workspaceEdit('extracted'), message: null);
      await ask();
      final second = await actions.submitName('Footer');
      slow.complete((edit: workspaceEdit('late'), message: null));

      expect(texts(second), <String>['extracted']);
      expect(await first, dropped);
    });
  });

  group('the light bulb', () {
    final fix = edit('Import a', group: DartActionGroup.fix);
    final ignore = edit('Ignore a', group: DartActionGroup.fix, isIgnore: true);
    late List<(String, LspRange, bool)> asked;
    late FutureOr<List<DartCodeAction>?> Function() given;

    setUp(() {
      asked = <(String, LspRange, bool)>[];
      given = () => <DartCodeAction>[fix];
      analysis.onCodeActions = (path, text, range, forBulb) {
        asked.add((text, range, forBulb));
        return given();
      };
    });

    DartDiagnostic problem(int line, {int? endLine, String message = 'Undefined name'}) =>
        DartDiagnostic(
          range: LspRange(
            start: LspPosition(line: line, character: 4),
            end: LspPosition(line: endLine ?? line, character: 9),
          ),
          severity: DartSeverity.hint,
          message: message,
        );

    void report(List<DartDiagnostic> diagnostics) => document.setDiagnostics(diagnostics);

    void caret(int index, [int offset = 0]) =>
        document.editing.selection = CodeLineSelection.collapsed(index: index, offset: offset);

    /// The caret rests long enough, and what is asked is answered.
    void rest(FakeAsync async) => async.elapse(CodeActionsController.bulbAfter);

    /// The line of a bulb that tells of a fix.
    int? fixLine() => switch (actions.bulb.value) {
      (:final int line, isFix: true) => line,
      _ => null,
    };

    /// The questions about [line].
    int asksOf(int line) => asked.where((ask) => ask.$2.end.line == line).length;

    String range() => '${asked.single.$2.start}-${asked.single.$2.end}';

    test('comes 300 ms after the diagnostics of the line of the caret', () {
      fakeAsync((async) {
        report(<DartDiagnostic>[problem(2)]);
        async.elapse(const Duration(milliseconds: 299));
        expect(asked, isEmpty);

        async.elapse(const Duration(milliseconds: 1));
        expect((asked.single.$1, range(), asked.single.$3), (source, '2:6-2:6', true));
        expect(fixLine(), 2);
        expect(told, 0);
        expect(actions.open, isFalse);
        expect(actions.asking, isFalse);
      });
    });

    test('comes in a tab that has diagnostics when it is shown', () {
      fakeAsync((async) {
        report(<DartDiagnostic>[problem(2)]);
        actions.dispose();
        actions = CodeActionsController(document: document, analysis: analysis);
        rest(async);
        expect(fixLine(), 2);
      });
    });

    test('counts document lines below a folded block', () {
      fakeAsync((async) {
        document.editing.collapseChunk(1, 3);
        caret(4, 3);
        report(<DartDiagnostic>[problem(5)]);
        rest(async);
        expect(range(), '5:3-5:3');
        expect(fixLine(), 5);
      });
    });

    test('is about the end of a selection that moves', () {
      fakeAsync((async) {
        document.editing.selection = const CodeLineSelection(
          baseIndex: 5,
          baseOffset: 3,
          extentIndex: 2,
          extentOffset: 7,
        );
        report(<DartDiagnostic>[problem(2)]);
        rest(async);
        expect(range(), '2:7-2:7');
        expect(fixLine(), 2);
      });
    });

    test('is for every line of a diagnostic and no other', () {
      fakeAsync((async) {
        report(<DartDiagnostic>[problem(1, endLine: 3)]);
        final lines = <int>[];
        for (var line = 0; line < 5; line++) {
          caret(line);
          rest(async);
          if (fixLine() case final lit?) lines.add(lit);
        }
        expect(lines, <int>[1, 2, 3]);
        expect(asked, hasLength(5));
      });
    });

    test('asks once about a line without a diagnostic, and nothing while the caret rests', () {
      fakeAsync((async) {
        caret(3);
        rest(async);
        expect(range(), '3:0-3:0');
        expect(actions.bulb.value, isNull, reason: 'no diagnostic tells of the fix');
        expect(async.pendingTimers, isEmpty);
        async.elapse(const Duration(minutes: 1));
        expect(asked, hasLength(1));
      });
    });

    test('asks once for ten keystrokes, after the last', () {
      fakeAsync((async) {
        report(<DartDiagnostic>[problem(2)]);
        for (var i = 0; i < 10; i++) {
          document.editing.replaceSelection('x');
          async.elapse(const Duration(milliseconds: 100));
        }
        async.elapse(const Duration(milliseconds: 199));
        expect(asked, isEmpty);
        async.elapse(const Duration(milliseconds: 1));
        expect(asked.single.$1, contains('xxxxxxxxxx'));
        expect(fixLine(), 2);
      });
    });

    test('waits for a caret that moves along the line, and then stays', () {
      fakeAsync((async) {
        report(<DartDiagnostic>[problem(2)]);
        for (var i = 0; i < 5; i++) {
          async.elapse(const Duration(milliseconds: 200));
          caret(2, i);
        }
        expect(asked, isEmpty);
        rest(async);
        expect(range(), '2:4-2:4');

        caret(2, 9);
        expect(fixLine(), 2);
        rest(async);
        expect(asked, hasLength(1));
        expect(fixLine(), 2);
      });
    });

    for (final (name, answer) in <(String, FutureOr<List<DartCodeAction>?> Function())>[
      ('only "Ignore …"', () => <DartCodeAction>[ignore]),
      ('nothing', () => const <DartCodeAction>[]),
      (
        'a fix in another file',
        () => <DartCodeAction>[
          edit('Create class', group: DartActionGroup.fix, file: '/p/lib/other.dart'),
        ],
      ),
      ('a failure', () => null),
    ]) {
      test('does not come for $name', () {
        fakeAsync((async) {
          given = answer;
          report(<DartDiagnostic>[problem(2)]);
          rest(async);
          expect(asked, hasLength(1));
          expect(actions.bulb.value, isNull);
          expect(told, 0);
        });
      });
    }

    for (final (name, change, line) in <(String, void Function(), int?)>[
      ('an edit', () => document.editing.replaceSelection('x'), 2),
      ('a move to another line', () => caret(3), null),
      ('new diagnostics', () => report(<DartDiagnostic>[problem(2, message: 'Other')]), 2),
      ('no diagnostics', () => report(const <DartDiagnostic>[]), null),
    ]) {
      test('goes with $name', () {
        fakeAsync((async) {
          report(<DartDiagnostic>[problem(2)]);
          rest(async);
          expect(fixLine(), 2);

          change();
          expect(actions.bulb.value, isNull);
          async.elapse(const Duration(milliseconds: 299));
          expect(asked, hasLength(1));
          async.elapse(const Duration(milliseconds: 1));
          expect(fixLine(), line);
          expect(asksOf(line ?? 2), name == 'a move to another line' ? 1 : 2);
        });
      });
    }

    test('does not come for an answer after an edit or a move to another line', () {
      for (final change in <void Function()>[
        () => caret(3),
        () => document.editing.replaceSelection('x'),
      ]) {
        fakeAsync((async) {
          final slow = Completer<List<DartCodeAction>?>();
          given = () => slow.future;
          caret(2);
          report(<DartDiagnostic>[problem(2)]);
          asked.clear();
          rest(async);
          expect(asked, hasLength(1));
          change();
          slow.complete(<DartCodeAction>[fix]);
          async.flushMicrotasks();
          expect(actions.bulb.value, isNull);
          report(const <DartDiagnostic>[]);
        });
      }
    });

    test('does not come for an answer once the caret rests elsewhere', () {
      fakeAsync((async) {
        final slow = Completer<List<DartCodeAction>?>();
        given = () => slow.future;
        report(<DartDiagnostic>[problem(2)]);
        rest(async);
        expect(asked, hasLength(1));
        caret(3);
        rest(async);
        slow.complete(<DartCodeAction>[fix]);
        async.flushMicrotasks();
        expect(actions.bulb.value, isNull);
      });
    });

    test('asks nothing again on the way back to the line', () {
      fakeAsync((async) {
        report(<DartDiagnostic>[problem(2)]);
        rest(async);
        caret(3);
        rest(async);
        caret(2);
        expect(actions.bulb.value, isNull);
        rest(async);
        expect(fixLine(), 2);
        expect(asksOf(2), 1);
      });
    });

    test('asks nothing again back on the line before the answer', () {
      fakeAsync((async) {
        final slow = Completer<List<DartCodeAction>?>();
        given = () => slow.future;
        report(<DartDiagnostic>[problem(2)]);
        rest(async);
        caret(3);
        caret(2);
        async.elapse(const Duration(milliseconds: 100));
        slow.complete(<DartCodeAction>[fix]);
        async.flushMicrotasks();
        expect(actions.bulb.value, isNull, reason: 'the caret has not rested yet');
        async.elapse(const Duration(milliseconds: 200));
        expect(fixLine(), 2);
        expect(asked, hasLength(1));
      });
    });

    test('is of the line asked about last when an older answer comes later', () {
      fakeAsync((async) {
        final first = Completer<List<DartCodeAction>?>();
        given = () => first.future;
        report(<DartDiagnostic>[problem(2), problem(3)]);
        rest(async);
        given = () => <DartCodeAction>[ignore];
        caret(3);
        rest(async);
        first.complete(<DartCodeAction>[fix]);
        async.flushMicrotasks();
        expect(asked, hasLength(2));
        expect(actions.bulb.value, isNull);
      });
    });

    test('asks once about each of two lines the caret goes between', () {
      fakeAsync((async) {
        given = () => <DartCodeAction>[if (asked.length == 1) fix else ignore];
        report(<DartDiagnostic>[problem(2), problem(3)]);
        for (var i = 0; i < 3; i++) {
          caret(2);
          rest(async);
          expect(fixLine(), 2);
          caret(3);
          rest(async);
          expect(actions.bulb.value, isNull);
        }
        expect(asked, hasLength(2));
      });
    });

    test('asks again after a failure, back on the line', () {
      fakeAsync((async) {
        final answer = given;
        given = () => null;
        report(<DartDiagnostic>[problem(2)]);
        rest(async);
        given = answer;
        rest(async);
        expect(asked, hasLength(1), reason: 'the caret has not moved');

        caret(3);
        caret(2);
        rest(async);
        expect(asked, hasLength(2));
        expect(fixLine(), 2);
      });
    });

    group('with a server that starts, for a caret that stays,', () {
      /// The tab, made where the clock is fake: what it hears of the server runs where it was made.
      void inFakeTab(void Function(FakeAsync async) body) => fakeAsync((async) {
        actions.dispose();
        actions = CodeActionsController(document: document, analysis: analysis);
        body(async);
        actions.dispose();
        async.flushMicrotasks();
        // For tearDown.
        report(const <DartDiagnostic>[]);
        actions = CodeActionsController(document: document, analysis: analysis);
      });

      /// The server runs and ends its first analysis, with the same diagnostics as before.
      void endAnalysis(FakeAsync async) {
        analysis.status.value = const DartAnalysisStatus.ready();
        report(<DartDiagnostic>[problem(2)]);
        analysis.endFirstAnalysis(<String>{path});
        async.flushMicrotasks();
      }

      test('comes after its first analysis when the caret rested before', () {
        inFakeTab((async) {
          analysis.status.value = const DartAnalysisStatus.starting();
          report(<DartDiagnostic>[problem(2)]);
          rest(async);
          expect(asked, isEmpty);

          endAnalysis(async);
          expect(asked, isEmpty);
          rest(async);
          expect(fixLine(), 2);
          expect(asked, hasLength(1));
        });
      });

      test('comes although the server knew of no fix before', () {
        inFakeTab((async) {
          final answer = given;
          given = () => const <DartCodeAction>[];
          report(<DartDiagnostic>[problem(2)]);
          rest(async);
          expect(asked, hasLength(1));
          expect(actions.bulb.value, isNull);

          given = answer;
          endAnalysis(async);
          rest(async);
          expect(fixLine(), 2);
        });
      });

      test('comes although an early answer without a fix is late', () {
        inFakeTab((async) {
          final answer = given;
          final early = Completer<List<DartCodeAction>?>();
          given = () => early.future;
          report(<DartDiagnostic>[problem(2)]);
          rest(async);
          given = answer;
          endAnalysis(async);
          early.complete(const <DartCodeAction>[]);
          rest(async);
          expect(fixLine(), 2);
        });
      });

      test('comes when the text changed while the server slept', () {
        inFakeTab((async) {
          report(<DartDiagnostic>[problem(2)]);
          rest(async);
          expect(fixLine(), 2);

          analysis.status.value = const DartAnalysisStatus.idle();
          files.put(path, '$source// new', notify: false);
          document.reloadFromDisk().ignore();
          async.flushMicrotasks();
          expect(document.editing.text, endsWith('// new'));
          expect(actions.bulb.value, isNull);
          rest(async);
          expect(asked, hasLength(1));

          endAnalysis(async);
          rest(async);
          expect(fixLine(), 2);
        });
      });

      test('stays on, and what is known of a fix is kept', () {
        inFakeTab((async) {
          report(<DartDiagnostic>[problem(2)]);
          rest(async);
          endAnalysis(async);
          expect(fixLine(), 2);
          expect(async.pendingTimers, isEmpty);

          caret(3);
          caret(2);
          rest(async);
          expect(fixLine(), 2);
          expect(asked, hasLength(1));
        });
      });

      test('asks nothing after dispose', () {
        inFakeTab((async) {
          analysis.status.value = const DartAnalysisStatus.starting();
          report(<DartDiagnostic>[problem(2)]);
          rest(async);
          actions.dispose();
          endAnalysis(async);
          expect(async.pendingTimers, isEmpty);
          actions = CodeActionsController(document: document, analysis: analysis);
        });
      });
    });

    group('is gray', () {
      /// The caret on the name of the widget of line 2, where alone the server knows of changes.
      const onWidget = LspPosition(line: 2, character: 4);

      setUp(() {
        analysis.onCodeActions = (path, text, range, forBulb) {
          asked.add((text, range, forBulb));
          return <DartCodeAction>[if (range.start == onWidget) ...wraps];
        };
      });

      const gray = (line: 2, isFix: false);

      test('300 ms after the caret stopped on a widget, without a diagnostic', () {
        fakeAsync((async) {
          caret(2, 4);
          async.elapse(const Duration(milliseconds: 299));
          expect(asked, isEmpty);
          async.elapse(const Duration(milliseconds: 1));
          expect((range(), asked.single.$3), ('2:4-2:4', true));
          expect(actions.bulb.value, gray);
          expect(told, 0);
        });
      });

      test('on the widget only, not on the rest of its line', () {
        fakeAsync((async) {
          caret(2, 9);
          rest(async);
          expect(actions.bulb.value, isNull);
          caret(2, 4);
          rest(async);
          expect(actions.bulb.value, gray);

          caret(2, 9);
          expect(actions.bulb.value, gray, reason: 'it does not flicker along the line');
          rest(async);
          expect(actions.bulb.value, isNull);
          expect(asked, hasLength(2), reason: 'both places are known');
        });
      });

      test('for a widget selected in its line, not for several lines', () {
        fakeAsync((async) {
          document.editing.selection = const CodeLineSelection(
            baseIndex: 2,
            baseOffset: 4,
            extentIndex: 2,
            extentOffset: 9,
          );
          rest(async);
          expect(range(), '2:4-2:9');
          expect(actions.bulb.value, gray);

          document.editing.selection = const CodeLineSelection(
            baseIndex: 1,
            baseOffset: 0,
            extentIndex: 2,
            extentOffset: 4,
          );
          rest(async);
          expect(actions.bulb.value, isNull);
        });
      });

      test('until another line or an edit', () {
        for (final change in <void Function()>[
          () => caret(3),
          () => document.editing.replaceSelection('x'),
        ]) {
          fakeAsync((async) {
            caret(2, 4);
            rest(async);
            expect(actions.bulb.value, gray);
            change();
            expect(actions.bulb.value, isNull);
            rest(async);
          });
        }
      });

      test('through new diagnostics, and yellow once they bring a fix', () {
        fakeAsync((async) {
          caret(2, 4);
          rest(async);
          analysis.onCodeActions = (path, text, range, forBulb) => <DartCodeAction>[fix, ...wraps];
          report(<DartDiagnostic>[problem(2)]);
          expect(actions.bulb.value, gray);
          rest(async);
          expect(actions.bulb.value, (line: 2, isFix: true));
        });
      });

      test('beside "Ignore …", and with a fix no diagnostic tells of', () {
        for (final (action, diagnostics) in <(DartCodeAction, List<DartDiagnostic>)>[
          (ignore, <DartDiagnostic>[problem(2)]),
          (fix, const <DartDiagnostic>[]),
        ]) {
          fakeAsync((async) {
            analysis.onCodeActions = (path, text, range, forBulb) => <DartCodeAction>[
              action,
              ...wraps,
            ];
            report(diagnostics);
            caret(2, 4);
            rest(async);
            expect(actions.bulb.value, gray);
            caret(0);
            rest(async);
          });
        }
      });

      test('until a place on the line the server does not answer about', () {
        fakeAsync((async) {
          caret(2, 4);
          rest(async);
          expect(actions.bulb.value, gray);
          analysis.onCodeActions = (path, text, range, forBulb) => null;
          caret(2, 9);
          rest(async);
          expect(actions.bulb.value, isNull);
        });
      });

      test('not for an answer about a place the caret left', () {
        fakeAsync((async) {
          final slow = Completer<List<DartCodeAction>?>();
          analysis.onCodeActions = (path, text, range, forBulb) =>
              range.start == onWidget ? slow.future : const <DartCodeAction>[];
          caret(2, 4);
          rest(async);
          caret(2, 9);
          rest(async);
          slow.complete(wraps);
          async.flushMicrotasks();
          expect(actions.bulb.value, isNull);

          caret(2, 4);
          rest(async);
          expect(actions.bulb.value, gray);
        });
      });
    });

    test('stays while the menu opens and closes, and neither drops the other', () {
      fakeAsync((async) {
        final bulb = Completer<List<DartCodeAction>?>();
        given = () => bulb.future;
        report(<DartDiagnostic>[problem(2)]);
        rest(async);
        final menu = Completer<List<DartCodeAction>?>();
        given = () => menu.future;
        actions.show().ignore();
        expect(asked, hasLength(2));

        bulb.complete(<DartCodeAction>[fix]);
        async.flushMicrotasks();
        expect(fixLine(), 2);
        expect(actions.asking, isTrue);
        menu.complete(wraps);
        async.flushMicrotasks();
        expect(actions.rows, hasLength(3));
        expect(fixLine(), 2);

        actions.dismiss();
        rest(async);
        expect(fixLine(), 2);
        expect(asked, hasLength(2));
      });
    });

    test('asks and shows nothing after dispose', () {
      fakeAsync((async) {
        final slow = Completer<List<DartCodeAction>?>();
        given = () => slow.future;
        report(<DartDiagnostic>[problem(2)]);
        rest(async);
        final bulb = actions.bulb;
        actions.dispose();
        slow.complete(<DartCodeAction>[fix]);
        async.flushMicrotasks();
        expect(bulb.value, isNull);

        actions = CodeActionsController(document: document, analysis: analysis)..dispose();
        report(<DartDiagnostic>[problem(2, message: 'Other')]);
        expect(async.pendingTimers, isEmpty);
        expect(asked, hasLength(1));
        // For tearDown.
        actions = CodeActionsController(document: document, analysis: analysis);
        report(const <DartDiagnostic>[]);
      });
    });
  });
}
