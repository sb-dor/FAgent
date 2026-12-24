import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/code_view/controller/action_edit.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';

void main() {
  /// `Text('one')` is at 4:10–4:21.
  const page =
      'Widget build(BuildContext context) {\n'
      '  return Center(\n'
      '      child: Column(\n'
      '        children: [\n'
      "          Text('one'),\n"
      '        ],\n'
      '      ),\n'
      '  );\n'
      '}\n';

  CodeLineEditingController editor(String text, {int line = 0, int column = 0}) =>
      CodeLineEditingController.fromText(text)
        ..selection = CodeLineSelection.collapsed(index: line, offset: column);

  DartActionEdit edit(
    int line,
    int start,
    int end,
    String text, {
    int? endLine,
    bool isSnippet = false,
  }) => (
    edit: LspTextEdit(
      range: LspRange(
        start: LspPosition(line: line, character: start),
        end: LspPosition(line: endLine ?? line, character: end),
      ),
      newText: text,
    ),
    isSnippet: isSnippet,
  );

  DartActionEdit snippet(int line, int start, int end, String text) =>
      edit(line, start, end, text, isSnippet: true);

  group('one snippet', () {
    test('its first stop is selected and Tab goes to the next', () {
      final editing = editor(page, line: 4, column: 12);

      final session = applyActionEdits(editing, <DartActionEdit>[
        snippet(4, 10, 21, r"${1:widget}(${2:child}: Text('one'))"),
      ]);

      expect(editing.text, page.replaceFirst("Text('one')", "widget(child: Text('one'))"));
      expect(editing.selectedText, 'widget');
      expect(session?.next(), isTrue);
      expect(editing.selectedText, 'child');
      expect(session?.next(), isTrue);
      expect(session?.active, isFalse);
    });

    test(r'a lone $0 has the caret, and no line gets another indent', () {
      final editing = editor(page, line: 4, column: 12);
      const text =
          '(\n'
          '            padding: const EdgeInsets.all(8.0),\n'
          "            child: Text('one'),\n"
          '          )';

      final session = applyActionEdits(editing, <DartActionEdit>[
        snippet(4, 10, 21, text.replaceFirst('(', r'Padding($0')),
      ]);

      expect(session, isNull);
      expect(editing.text, page.replaceFirst("Text('one')", 'Padding$text'));
      expect(editing.selection, const CodeLineSelection.collapsed(index: 4, offset: 18));
    });

    test(r'the text of a lone $0 is selected', () {
      final editing = editor(page, line: 4, column: 12);

      final session = applyActionEdits(editing, <DartActionEdit>[
        snippet(
          4,
          10,
          21,
          'StreamBuilder(\n            stream: \${0:stream},\n            builder: (context) {\n'
          "              return Text('one');\n            }\n          )",
        ),
      ]);

      expect(session, isNull);
      expect(
        editing.selection,
        const CodeLineSelection(baseIndex: 5, baseOffset: 20, extentIndex: 5, extentOffset: 26),
      );
      expect(editing.selectedText, 'stream');
    });

    test('a stop with choices shows the first and has all of them', () {
      final editing = editor('class A {\n}\n', line: 0, column: 2);

      final session = applyActionEdits(editing, <DartActionEdit>[
        snippet(0, 9, 9, '\n  void \${1:missing}(\${2|int,num,Object|} \${3|a,i|}) {}'),
      ]);

      expect(editing.text, 'class A {\n  void missing(int a) {}\n}\n');
      expect(editing.selectedText, 'missing');
      expect(session?.next(), isTrue);
      expect(session?.choices, <String>['int', 'num', 'Object']);
    });
  });

  group('plain edits', () {
    test('an import above leaves the caret on its code', () {
      final editing = editor(List<String>.filled(14, 'foo();').join('\n'), line: 11, column: 4);

      final session = applyActionEdits(editing, <DartActionEdit>[
        edit(0, 0, 0, "import 'package:probe/other.dart';\n"),
      ]);

      expect(session, isNull);
      expect(editing.codeLines.first.text, "import 'package:probe/other.dart';");
      expect(editing.selection, const CodeLineSelection.collapsed(index: 12, offset: 4));
    });

    test('are taken as they are', () {
      const text = 'print("\${1:a} \$name \$0 \\n \\} }");\n';
      final editing = editor('a;\nb;\n', line: 1, column: 1);

      final session = applyActionEdits(editing, <DartActionEdit>[edit(1, 0, 0, text)]);

      expect(session, isNull);
      expect(editing.text, 'a;\n${text}b;\n');
      expect(editing.selection, const CodeLineSelection.collapsed(index: 2, offset: 1));
    });

    test('that begin at one place keep their order', () {
      final editing = editor('  child: Column(\n  ),\n');

      // "Convert to children:" of the server.
      applyActionEdits(editing, <DartActionEdit>[
        edit(0, 7, 7, 'ren'),
        edit(0, 9, 9, '['),
        edit(0, 9, 3, '\n    Column(\n    ),\n  ]', endLine: 1),
      ]);

      expect(editing.text, '  children: [\n    Column(\n    ),\n  ],\n');
    });

    test('none change nothing and make no undo step', () {
      final editing = CodeLineEditingController.fromText(page);

      expect(applyActionEdits(editing, const <DartActionEdit>[]), isNull);

      expect(editing.text, page);
      expect(editing.canUndo, isFalse);
    });
  });

  group('several edits with a snippet', () {
    test('all are right in any order, and one undo takes them back', () {
      const text = 'a;\nbb;\n  c;\n';
      final edits = <DartActionEdit>[
        edit(0, 0, 0, 'import;\n\n'),
        edit(1, 0, 2, 'b'),
        snippet(2, 2, 3, r'${1:f}(${2:c})'),
      ];
      for (final order in <List<DartActionEdit>>[edits, edits.reversed.toList()]) {
        final editing = editor(text, line: 2, column: 3);

        final session = applyActionEdits(editing, order);

        expect(editing.text, 'import;\n\na;\nb;\n  f(c);\n');
        expect(
          editing.selection,
          const CodeLineSelection(baseIndex: 4, baseOffset: 2, extentIndex: 4, extentOffset: 3),
        );
        expect(session?.next(), isTrue);
        expect(editing.selectedText, 'c');

        editing.undo();
        expect(editing.text, text);
        expect(editing.selection, const CodeLineSelection.collapsed(index: 2, offset: 3));
      }
    });

    test('those before it on its line, one of them ending there, move it', () {
      final editing = editor('x\nyy a = b + c;');

      applyActionEdits(editing, <DartActionEdit>[
        edit(1, 5, 6, ':='),
        edit(0, 1, 2, '', endLine: 1),
        snippet(1, 11, 12, r'${1:f}(${2:c})'),
        edit(1, 7, 8, 'long'),
        edit(1, 12, 13, ''),
      ]);

      expect(editing.text, 'x a := long + f(c)');
      expect(editing.selectedText, 'f');
    });

    test('a plain one at the place of the snippet, listed before or after it', () {
      final plain = edit(0, 1, 1, '1\n2');
      final marked = snippet(0, 1, 1, r'${1:f}(${2:c})');
      for (final (order, gives) in <(List<DartActionEdit>, String)>[
        (<DartActionEdit>[plain, marked], 'a1\n2f(c)b'),
        (<DartActionEdit>[marked, plain], 'af(c)1\n2b'),
      ]) {
        final editing = editor('ab');

        applyActionEdits(editing, order);

        expect(editing.text, gives);
        expect(editing.selectedText, 'f');
      }
    });

    test('the first in the text with places for Tab is filled in, the others are written out', () {
      final editing = editor('a;\nb;\nc;\n');

      final session = applyActionEdits(editing, <DartActionEdit>[
        snippet(2, 0, 1, r'${1:last}($2)'),
        snippet(1, 0, 1, r'${1:first}(${2:x})'),
        snippet(0, 0, 1, r'${0:none}'),
      ]);

      expect(editing.text, 'none;\nfirst(x);\nlast();\n');
      expect(editing.selectedText, 'first');
      expect(session?.next(), isTrue);
      expect(editing.selectedText, 'x');
    });
  });

  test('a file with Windows line breaks has the edit in its place and keeps them', () async {
    const path = '/p/lib/main.dart';
    final files = MemoryCodeFilesRepository(files: <String, String>{path: 'a;\r\nb;\r\n  c;\r\n'});
    final document = await CodeDocument.open(path, files: files);
    addTearDown(document.dispose);

    final session = applyActionEdits(document.editing, <DartActionEdit>[
      edit(0, 0, 0, 'import;\r\n'),
      snippet(2, 2, 3, '\${1:f}(\r\n    \${2:c},\r\n  )'),
    ]);

    expect(document.editing.selectedText, 'f');
    expect(session?.next(), isTrue);
    expect(document.editing.selectedText, 'c');
    await document.save();
    expect(files.files[path], 'import;\r\na;\r\nb;\r\n  f(\r\n    c,\r\n  );\r\n');
  });

  test('a folded block above is opened first', () {
    final editing = editor('void a() {\n  1;\n  2;\n}\nc;\n')..collapseChunk(0, 3);

    applyActionEdits(editing, <DartActionEdit>[snippet(4, 0, 1, r'${1:f}(${2:c})')]);

    expect(editing.codeLines.length, editing.lineCount);
    expect(editing.text, 'void a() {\n  1;\n  2;\n}\nf(c);\n');
    expect(editing.selection.startIndex, 4);
    expect(editing.selectedText, 'f');
  });
}
