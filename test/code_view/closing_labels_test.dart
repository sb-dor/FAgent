import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_closing_label.dart';
import 'package:flutter_code_agent/code_view/controller/closing_labels.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/memory_dart_analysis_repository.dart';

void main() {
  group('labelTexts', () {
    test('joins the labels of one line in the order of the server', () {
      expect(
        labelTexts(const <DartClosingLabel>[
          (label: 'Column', line: 4),
          (label: 'Scaffold', line: 7),
          (label: 'Center', line: 4),
        ]),
        <int, String>{4: '// Column, Center', 7: '// Scaffold'},
      );
    });

    test('has nothing without labels', () {
      expect(labelTexts(const <DartClosingLabel>[]), isEmpty);
    });
  });

  group('movedLabels', () {
    const code = <String>[
      'final a = Scaffold(', // 0
      '  body: Column(', //    1
      '    children: [', //    2
      '      b,', //           3
      '    ],', //             4
      '  ),', //               5
      ');', //                 6
      'final z = 1;', //       7
    ];
    const labels = <int, String>{4: '// <Widget>[]', 5: '// Column', 6: '// Scaffold'};

    /// [labels] by their text, and the line each is on in [after].
    Map<String, int> moved(List<String> after, {List<String> before = code}) => <String, int>{
      for (final MapEntry(:key, :value) in movedLabels(labels, before, after).entries)
        value.substring(3): key,
    };

    List<String> replaced(int from, int to, List<String> lines) => <String>[
      ...code.take(from),
      ...lines,
      ...code.skip(to),
    ];

    test('the same text, also in new strings, changes nothing', () {
      expect(movedLabels(labels, code, code), same(labels));
      final copies = <String>[for (final line in code) String.fromCharCodes(line.codeUnits)];
      expect(movedLabels(labels, code, copies), same(labels));
    });

    test('a letter on the line of a label moves nothing', () {
      expect(movedLabels(labels, code, replaced(5, 6, <String>['  )x,'])), same(labels));
      expect(movedLabels(labels, code, replaced(3, 4, <String>['      bc,'])), same(labels));
    });

    test('an edit in several lines below each other moves nothing', () {
      expect(
        movedLabels(labels, code, replaced(4, 7, <String>['    ]x,', '  )x,', ')x;'])),
        labels,
      );
    });

    test('Enter above, on and below the line of a label', () {
      expect(moved(replaced(0, 0, <String>[''])), <String, int>{
        '<Widget>[]': 5,
        'Column': 6,
        'Scaffold': 7,
      });
      // At its end, at its start and in its middle: the label stays with the bracket.
      expect(moved(replaced(5, 6, <String>['  ),', '  '])), <String, int>{
        '<Widget>[]': 4,
        'Column': 5,
        'Scaffold': 7,
      });
      for (final lines in const <List<String>>[
        <String>['  ', '  ),'],
        <String>['', '    ),'],
      ]) {
        expect(moved(replaced(5, 6, lines)), <String, int>{
          '<Widget>[]': 4,
          'Column': 6,
          'Scaffold': 7,
        }, reason: '$lines');
      }
      expect(moved(replaced(5, 6, <String>['  )', '  ,'])), containsPair('Column', 5));
      expect(moved(replaced(7, 7, <String>[''])), <String, int>{
        '<Widget>[]': 4,
        'Column': 5,
        'Scaffold': 6,
      });
    });

    test('code split before the bracket keeps the label with the bracket', () {
      const before = <String>['f(', '  a, b),', ');'];
      const after = <String>['f(', '  a,', '  b),', ');'];
      expect(movedLabels(const <int, String>{1: '// B', 2: '// F'}, before, after), <int, String>{
        2: '// B',
        3: '// F',
      });
      // And back: the lines are joined again.
      expect(movedLabels(const <int, String>{2: '// B', 3: '// F'}, after, before), <int, String>{
        1: '// B',
        2: '// F',
      });
    });

    test('the label of a deleted line goes', () {
      expect(moved(replaced(5, 6, const <String>[])), <String, int>{
        '<Widget>[]': 4,
        'Scaffold': 5,
      });
      expect(movedLabels(labels, code, const <String>['']), isEmpty);
    });

    test('a paste of several lines moves those below it, and drops those it replaces', () {
      expect(moved(replaced(3, 3, <String>['x(', '  1,', '),'])), <String, int>{
        '<Widget>[]': 7,
        'Column': 8,
        'Scaffold': 9,
      });
      expect(moved(replaced(3, 6, <String>['x', 'y'])), <String, int>{'Scaffold': 5});
    });

    test('the text formatted as a whole: each stays with its bracket', () {
      const after = <String>[
        'final a = Scaffold(',
        '    body: Column(',
        '        children: [',
        '            b,',
        '        ],',
        '    ),',
        ');',
        '',
        'final z = 1;',
      ];
      expect(moved(after), <String, int>{'<Widget>[]': 4, 'Column': 5, 'Scaffold': 6});
    });

    test('an import added above together with a change below moves those between', () {
      final after = <String>["import 'b.dart';", ...code.take(7), 'final z = B();'];
      expect(moved(after), <String, int>{'<Widget>[]': 5, 'Column': 6, 'Scaffold': 7});
      // Its undo.
      expect(movedLabels(movedLabels(labels, code, after), after, code), labels);
    });

    test('an undo brings them back to their lines', () {
      final after = replaced(1, 1, <String>['  a: 1,', '  c: 2,']);
      expect(movedLabels(movedLabels(labels, code, after), after, code), labels);
    });

    test('unrelated code in place of the lines drops their labels', () {
      expect(moved(replaced(5, 7, <String>['var a;', 'var b;'])), <String, int>{'<Widget>[]': 4});
      expect(moved(replaced(5, 7, <String>['a(),', 'b(1);'])), <String, int>{'<Widget>[]': 4});
      // One line, and one that lost its bracket.
      expect(moved(replaced(5, 6, <String>['var a;'])), <String, int>{
        '<Widget>[]': 4,
        'Scaffold': 6,
      });
      expect(moved(replaced(5, 6, <String>['  ,'])), <String, int>{'<Widget>[]': 4, 'Scaffold': 6});
      // A bracket at another place among them is another one.
      expect(moved(replaced(4, 7, <String>['a', 'b', ']', 'c'])), isEmpty);
      expect(moved(replaced(5, 6, <String>['a', 'b', '];'])), <String, int>{
        '<Widget>[]': 4,
        'Scaffold': 8,
      });
    });

    test('a block indented anew keeps its labels', () {
      expect(
        moved(replaced(1, 6, <String>[for (final line in code.sublist(1, 6)) '    $line'])),
        <String, int>{'<Widget>[]': 4, 'Column': 5, 'Scaffold': 6},
      );
      expect(moved(replaced(4, 7, <String>['  ],', '),', '  );'])), <String, int>{
        '<Widget>[]': 4,
        'Column': 5,
        'Scaffold': 6,
      });
    });

    test('of brackets that look alike each keeps its place in their order', () {
      const before = <String>['),', '),', 'x', '),'];
      const alike = <int, String>{0: '// A', 1: '// B', 3: '// C'};
      expect(movedLabels(alike, before, const <String>['),', 'x', '),', '),']), <int, String>{
        0: '// A',
        2: '// B',
        3: '// C',
      });
      expect(movedLabels(alike, before, const <String>['x', '),', '),', '),']), <int, String>{
        1: '// A',
        2: '// B',
        3: '// C',
      });
      // One of them is gone from changed code: which is not clear.
      expect(
        movedLabels(
          const <int, String>{1: '// A', 2: '// B'},
          const <String>['a', '),', '),', 'b'],
          const <String>['c', '),', 'd'],
        ),
        isEmpty,
      );
      // Here it is: only one looks like it.
      expect(
        movedLabels(
          const <int, String>{1: '// A', 2: '// B'},
          const <String>['a', '),', '];', 'b'],
          const <String>['c', '];', 'd'],
        ),
        <int, String>{1: '// B'},
      );
    });

    test('a bracket in a string does not cost a line its label', () {
      const before = <String>['a(', "  ':(')", 'b'];
      const one = <int, String>{1: '// A'};
      expect(movedLabels(one, before, const <String>['a(', "  ':((')", 'b']), same(one));
      expect(movedLabels(one, before, const <String>['x', 'a(', "  ':(')", 'c']), <int, String>{
        2: '// A',
      });
    });

    test('labels past the end of the text do no harm', () {
      const far = <int, String>{900: '// A'};
      expect(movedLabels(far, code, code.sublist(0, 2)), hasLength(1));
      expect(movedLabels(far, const <String>[], code), hasLength(1));
    });
  });

  group('CodeDocument', () {
    const path = '/p/a.dart';
    late MemoryCodeFilesRepository files;

    Future<CodeDocument> open({bool readOnly = false}) async {
      files = MemoryCodeFilesRepository(
        files: <String, String>{path: 'f(\n  g(\n    1,\n  ),\n);\n'},
      );
      final document = await CodeDocument.open(path, files: files, readOnly: readOnly);
      addTearDown(document.dispose);
      return document;
    }

    const labels = <DartClosingLabel>[(label: 'G', line: 3), (label: 'F', line: 4)];
    const first = CodeLineSelection.collapsed(index: 0, offset: 0);

    test('labels move with an edit, its undo and a reload', () async {
      final document = await open();
      document.setLabels(labels);
      expect(document.labels.value, <int, String>{3: '// G', 4: '// F'});

      document.editing.replaceSelection('\n', first);
      expect(document.labels.value, <int, String>{4: '// G', 5: '// F'});
      document.editing.undo();
      expect(document.labels.value, <int, String>{3: '// G', 4: '// F'});

      files.put(path, '// new\nf(\n  g(\n    1,\n  ),\n);\n', notify: false);
      await document.reloadFromDisk();
      expect(document.labels.value, <int, String>{4: '// G', 5: '// F'});
    });

    const g = CodeLineSelection.collapsed(index: 3, offset: 0);
    const all = <int, String>{3: '// G', 4: '// F'};

    test('a deletion undone brings them back, and its redo takes them away again', () async {
      final document = await open();
      document.setLabels(labels);
      document.editing
        ..selection = g
        ..deleteSelectionLines();
      expect(document.labels.value, <int, String>{3: '// F'});
      document.editing.undo();
      expect(document.labels.value, all);
      document.editing.redo();
      expect(document.labels.value, <int, String>{3: '// F'});
      document.editing.undo();
      expect(document.labels.value, all);

      document.editing
        ..selectAll()
        ..deleteSelection();
      expect(document.labels.value, isEmpty);
      document.editing.undo();
      expect(document.labels.value, all);
      document.editing.redo();
      expect(document.labels.value, isEmpty);
    });

    test('the same text typed or read again has them again', () async {
      final document = await open();
      document.setLabels(labels);
      document.editing.text = 'x';
      expect(document.labels.value, isEmpty);
      document.editing.text = 'f(\n  g(\n    1,\n  ),\n);\n';
      expect(document.labels.value, all);
    });

    test('labels that come after a deletion are the ones kept from then on', () async {
      final document = await open();
      document.setLabels(labels);
      document.editing
        ..selection = g
        ..deleteSelectionLines();
      document.setLabels(const <DartClosingLabel>[(label: 'H', line: 3)]);
      document.editing
        ..replaceSelection('\n', first)
        ..undo();
      expect(document.labels.value, <int, String>{3: '// H'});
      document.editing.undo();
      expect(document.labels.value, <int, String>{4: '// H'});
    });

    // What the analysis server says of these texts: it goes by the brackets, whatever stands
    // around them.
    for (final (name, code, line, moves) in <(String, String, int, List<(int, Map<int, String>)>)>[
      (
        'a plain line up',
        'f(\n  g(\n    1,\n  ),\n);\nvar x;\n',
        5,
        <(int, Map<int, String>)>[
          (-1, <int, String>{3: '// G', 5: '// F'}),
          (-1, <int, String>{4: '// G', 5: '// F'}),
          (1, <int, String>{3: '// G', 5: '// F'}),
          (1, all),
        ],
      ),
      (
        'a plain line down',
        'f(\n  g(\n    1,\n  ),\n);\nvar x;\n',
        2,
        <(int, Map<int, String>)>[
          (1, <int, String>{2: '// G', 4: '// F'}),
          (1, <int, String>{2: '// G', 3: '// F'}),
        ],
      ),
      (
        'a bracket line up',
        'f(\n  g(\n    1,\n  ),\n);\nvar x;\n',
        4,
        <(int, Map<int, String>)>[
          (-1, all),
          (-1, <int, String>{2: '// G', 4: '// F'}),
        ],
      ),
      (
        'a bracket line down',
        'f(\n  g(\n    1,\n  ),\n);\nvar x;\n',
        3,
        <(int, Map<int, String>)>[
          (1, all),
          (1, <int, String>{3: '// G', 5: '// F'}),
        ],
      ),
    ]) {
      test('⌥↑ and ⌥↓: $name', () async {
        final document = await open();
        document.editing.text = code;
        document.setLabels(labels);
        document.editing.selection = CodeLineSelection.collapsed(index: line, offset: 0);
        for (final (by, expected) in moves) {
          by < 0
              ? document.editing.moveSelectionLinesUp()
              : document.editing.moveSelectionLinesDown();
          expect(document.labels.value, expected, reason: document.editing.text);
        }
      });
    }

    test('the last of three bracket lines moved up twice', () async {
      final document = await open();
      document.editing.text = 'f(\n  g(\n    [\n    ],\n  ),\n);\n';
      document.setLabels(const <DartClosingLabel>[
        (label: 'L', line: 3),
        (label: 'G', line: 4),
        (label: 'F', line: 5),
      ]);
      document.editing
        ..selection = const CodeLineSelection.collapsed(index: 5, offset: 0)
        ..moveSelectionLinesUp()
        ..moveSelectionLinesUp();
      expect(document.labels.value, <int, String>{3: '// L', 4: '// G', 5: '// F'});
    });

    test('a fold, the caret and equal labels tell nobody', () async {
      final document = await open();
      document.setLabels(labels);
      var told = 0;
      document.labels.addListener(() => told++);

      document.editing
        ..collapseChunk(1, 3)
        ..selection = const CodeLineSelection.collapsed(index: 1, offset: 1);
      expect(document.editing.codeLines.length, lessThan(document.editing.lineCount));
      document.setLabels(labels);
      expect(told, 0);

      // The hidden lines count.
      document.editing.replaceSelection('\n', first);
      expect(document.labels.value, <int, String>{4: '// G', 5: '// F'});
    });

    test('turned off there are none, on again those of the server, moved since', () async {
      final document = await open();
      document
        ..setLabels(labels)
        ..labelsShown = false;
      expect(document.labels.value, isEmpty);

      document.editing
        ..replaceSelection('\n', first)
        ..replaceSelection('\n', first);
      expect(document.labels.value, isEmpty);
      document.labelsShown = true;
      expect(document.labels.value, <int, String>{5: '// G', 6: '// F'});

      // Labels that come meanwhile belong to the text they come for.
      document
        ..labelsShown = false
        ..setLabels(const <DartClosingLabel>[(label: 'G', line: 5)]);
      document.editing.replaceSelection('\n', first);
      expect(document.labels.value, isEmpty);
      document.labelsShown = true;
      expect(document.labels.value, <int, String>{6: '// G'});
    });

    test('a read-only document takes none', () async {
      final document = await open(readOnly: true);
      document.setLabels(labels);
      expect(document.labels.value, isEmpty);
    });
  });

  group('the workspace', () {
    const main = '/p/lib/main.dart';
    const other = '/p/lib/other.dart';
    const pubspec = '/p/pubspec.yaml';
    late MemoryDartAnalysisRepository analysis;
    late CodeViewRegistry registry;
    late CodeWorkspace workspace;

    setUp(() {
      analysis = MemoryDartAnalysisRepository();
      registry = CodeViewRegistry(
        files: MemoryCodeFilesRepository(
          files: <String, String>{
            for (final path in const <String>[main, other, pubspec]) path: 'f(\n  1,\n);\n',
          },
        ),
        state: MemoryCodeViewStateRepository(),
        analysisFor: (_) => analysis,
      );
      addTearDown(registry.dispose);
      workspace = registry.workspaceFor(projectId: 1, root: '/p');
    });

    Future<void> push(String path, {String label = 'F'}) async {
      analysis.pushLabels(DartFileLabels(path, <DartClosingLabel>[(label: label, line: 2)]));
      await pumpEventQueue();
    }

    test('passes the labels on to the open Dart file they are about', () async {
      final a = await workspace.tabs.open(main);
      final b = await workspace.tabs.open(other);
      final yaml = await workspace.tabs.open(pubspec);
      await push(main);
      await push(pubspec);
      await push('/p/lib/closed.dart');

      expect(a.labels.value, <int, String>{2: '// F'});
      expect(b.labels.value, isEmpty);
      expect(yaml.labels.value, isEmpty);
    });

    test('a file opened again has none until the server says them', () async {
      await workspace.tabs.open(main);
      await push(main);
      workspace.tabs.close(main);

      final again = await workspace.tabs.open(main);
      expect(again.labels.value, isEmpty);
      await push(main, label: 'G');
      expect(again.labels.value, <int, String>{2: '// G'});
    });

    test('the switch turns them off and on in every open file, also one opened later', () async {
      final a = await workspace.tabs.open(main);
      await push(main);

      registry.closingLabels.value = false;
      expect(a.labels.value, isEmpty);
      final b = await workspace.tabs.open(other);
      await push(other);
      expect(b.labels.value, isEmpty);

      registry.closingLabels.value = true;
      expect(a.labels.value, <int, String>{2: '// F'});
      expect(b.labels.value, <int, String>{2: '// F'});
    });

    test('a closed workspace does not hear of the switch', () async {
      final shown = _HeardSwitch();
      addTearDown(shown.dispose);
      final closed = CodeWorkspace(
        projectId: 2,
        root: '/p',
        files: MemoryCodeFilesRepository(),
        state: MemoryCodeViewStateRepository(),
        closingLabels: shown,
      );
      expect(shown.isHeard, isTrue);
      await closed.close();
      expect(shown.isHeard, isFalse);
    });
  });
}

/// The app setting; says whether anyone listens to it.
final class _HeardSwitch extends ValueNotifier<bool> {
  _HeardSwitch() : super(true);

  bool get isHeard => hasListeners;
}
