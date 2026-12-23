import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/code_view/controller/completion_edit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

void main() {
  CodeLineEditingController editor(String text, {required int line, required int column}) =>
      CodeLineEditingController.fromText(text)
        ..selection = CodeLineSelection.collapsed(index: line, offset: column);

  DartCompletion plain(
    String text, {
    LspTextEdit? edit,
    List<LspTextEdit> more = const <LspTextEdit>[],
  }) => DartCompletion(
    label: text,
    kind: DartCompletionKind.classType,
    insertText: text,
    edit: edit,
    additionalEdits: more,
  );

  LspRange range(int line, int start, [int? end, int? endLine]) => LspRange(
    start: LspPosition(line: line, character: start),
    end: LspPosition(line: endLine ?? line, character: end ?? start),
  );

  test('a plain completion replaces the word before the caret', () {
    final editing = editor('final x = Str;', line: 0, column: 13);

    final session = applyCompletion(
      editing,
      plain('String'),
      caret: const LspPosition(line: 0, character: 13),
    );

    expect(editing.text, 'final x = String;');
    expect(editing.selection, const CodeLineSelection.collapsed(index: 0, offset: 16));
    expect(session, isNull);
  });

  test('a completion with a textEdit replaces exactly its range', () {
    final editing = editor('foo.ba', line: 0, column: 6);

    applyCompletion(
      editing,
      plain(
        'bar()',
        edit: LspTextEdit(range: range(0, 4, 6), newText: 'bar()'),
      ),
      caret: const LspPosition(line: 0, character: 6),
    );

    expect(editing.text, 'foo.bar()');
  });

  test('an import added above shifts the main edit and the caret down one line', () {
    final editing = editor('void main() {\n  Uu\n}', line: 1, column: 4);

    applyCompletion(
      editing,
      plain(
        'Uuid',
        more: <LspTextEdit>[
          LspTextEdit(range: range(0, 0), newText: "import 'package:uuid/uuid.dart';\n\n"),
        ],
      ),
      caret: const LspPosition(line: 1, character: 4),
    );

    expect(editing.text, "import 'package:uuid/uuid.dart';\n\nvoid main() {\n  Uuid\n}");
    expect(editing.selection, const CodeLineSelection.collapsed(index: 3, offset: 6));

    editing.undo();
    expect(editing.text, 'void main() {\n  Uu\n}');
    expect(editing.selection, const CodeLineSelection.collapsed(index: 1, offset: 4));
  });

  test('edits above and below the word are applied where they belong', () {
    final editing = editor('a\n  Uu;\nb', line: 1, column: 4);

    applyCompletion(
      editing,
      plain(
        'U(\n)',
        more: <LspTextEdit>[
          LspTextEdit(range: range(2, 1), newText: '!'),
          LspTextEdit(range: range(0, 0, 1), newText: 'x\ny'),
          LspTextEdit(range: range(1, 0), newText: '/**/'),
        ],
      ),
      caret: const LspPosition(line: 1, character: 4),
    );

    expect(editing.text, 'x\ny\n/**/  U(\n  );\nb!');
    expect(editing.selection, const CodeLineSelection.collapsed(index: 3, offset: 3));
  });

  test('a line with an emoji and a tab inserts at the UTF-16 column', () {
    // '👋' is two UTF-16 units: the word `fo` ends at column 5.
    final editing = editor('👋\tfo = 1;', line: 0, column: 5);

    applyCompletion(editing, plain('foo'), caret: const LspPosition(line: 0, character: 5));

    expect(editing.text, '👋\tfoo = 1;');
  });

  test('a snippet is indented like its line and starts a session on its first stop', () {
    final editing = editor('class A {\n  st\n}', line: 1, column: 4);

    final session = applyCompletion(
      editing,
      const DartCompletion(
        label: 'stful',
        kind: DartCompletionKind.snippet,
        isSnippet: true,
        insertText: 'void \${1:name}() {\n  \$0\n}',
      ),
      caret: const LspPosition(line: 1, character: 4),
    );

    expect(editing.text, 'class A {\n  void name() {\n    \n  }\n}');
    expect(editing.selectedText, 'name');
    expect(session?.active, isTrue);
  });

  for (final (name, lineBreak) in const <(String, String)>[('CRLF', '\r\n'), ('CR', '\r')]) {
    group('text with $name', () {
      DartCompletion completion(
        String text, {
        bool isSnippet = false,
        List<LspTextEdit> more = const <LspTextEdit>[],
      }) => DartCompletion(
        label: 'x',
        kind: DartCompletionKind.snippet,
        isSnippet: isSnippet,
        insertText: text.replaceAll('\n', lineBreak),
        additionalEdits: more,
      );

      test('a snippet keeps its stops and mirrors in place', () {
        final editing = editor('  x', line: 0, column: 3);

        final session = applyCompletion(
          editing,
          completion(
            'class \${1:My} {\n  \$1();\n}\n\nclass _\${1:My}State {\$0}',
            isSnippet: true,
          ),
          caret: const LspPosition(line: 0, character: 3),
        )!;
        editing.replaceSelection('Card');
        session.onEdit();

        expect(
          editing.codeLines.asString(TextLineBreak.lf),
          '  class Card {\n    Card();\n  }\n  \n  class _CardState {}',
        );
      });

      test(r'the caret goes to a lone $0', () {
        final editing = editor('x', line: 0, column: 1);

        applyCompletion(
          editing,
          completion('a\nb\n  \$0c', isSnippet: true),
          caret: const LspPosition(line: 0, character: 1),
        );

        expect(editing.selection, const CodeLineSelection.collapsed(index: 2, offset: 2));
      });

      test('a plain text is indented, with the caret after it, below an import', () {
        final editing = editor('a\n  x;', line: 1, column: 3);

        applyCompletion(
          editing,
          completion(
            'f(\n  1)',
            more: <LspTextEdit>[
              LspTextEdit(range: range(0, 0), newText: 'import;\n\n'.replaceAll('\n', lineBreak)),
            ],
          ),
          caret: const LspPosition(line: 1, character: 3),
        );

        expect(editing.codeLines.asString(TextLineBreak.lf), 'import;\n\na\n  f(\n    1);');
        expect(editing.selection, const CodeLineSelection.collapsed(index: 4, offset: 6));
      });

      test('a snippet around the caret goes on after an import', () {
        final editing = editor('x', line: 0, column: 1);
        const caret = LspPosition(line: 0, character: 1);
        final outer = applyCompletion(
          editing,
          completion(r'${1:foo} $1 ${2:name}', isSnippet: true),
          caret: caret,
        )!;
        editing.replaceSelection('x');
        outer.onEdit();

        final session = applyCompletion(
          editing,
          completion(
            'Foo',
            more: <LspTextEdit>[
              LspTextEdit(range: range(0, 0), newText: 'import;\n'.replaceAll('\n', lineBreak)),
            ],
          ),
          caret: caret,
          within: outer,
        );

        expect(editing.codeLines.asString(TextLineBreak.lf), 'import;\nFoo Foo name');
        expect(session?.next(), isTrue);
        expect(editing.selectedText, 'name');
      });
    });
  }

  test('a snippet takes its variables, and undo gives the typed word back', () {
    final editing = editor('sl', line: 0, column: 2);

    final session = applyCompletion(
      editing,
      const DartCompletion(
        label: 'sl',
        kind: DartCompletionKind.snippet,
        isSnippet: true,
        insertText: r'class ${1:${TM_FILENAME_BASE/(.*)/${1:/pascalcase}/}} {$0}',
      ),
      caret: const LspPosition(line: 0, character: 2),
      variables: const <String, String>{'TM_FILENAME_BASE': 'user_card'},
    );

    expect(editing.text, 'class UserCard {}');
    expect(editing.selectedText, 'UserCard');

    editing.undo();
    session!.onEdit();
    expect(editing.text, 'sl');
    expect(session.active, isFalse);
  });

  test('a snippet around the caret goes on after edits above and below it', () {
    final editing = editor('top\nsn\nend', line: 1, column: 2);
    final session = applyCompletion(
      editing,
      const DartCompletion(
        label: 'sn',
        kind: DartCompletionKind.snippet,
        isSnippet: true,
        insertText: r'${1:Foo} $1 ${2:x}',
      ),
      caret: const LspPosition(line: 1, character: 2),
    )!;
    editing.replaceSelection('Str');
    session.onEdit();

    final after = applyCompletion(
      editing,
      plain(
        'StreamX',
        more: <LspTextEdit>[
          LspTextEdit(range: range(0, 0, 3), newText: 'a\nb'),
          LspTextEdit(range: range(2, 3), newText: '!'),
        ],
      ),
      caret: const LspPosition(line: 1, character: 3),
      within: session,
    );

    expect(after, same(session));
    expect(editing.text, 'a\nb\nStreamX StreamX x\nend!');
    expect(session.next(), isTrue);
    expect(editing.selectedText, 'x');
  });

  group(r'a snippet whose only stop is $0', () {
    DartCompletion snippet(String body, {List<LspTextEdit> more = const <LspTextEdit>[]}) =>
        DartCompletion(
          label: 'sn',
          kind: DartCompletionKind.snippet,
          isSnippet: true,
          insertText: body,
          additionalEdits: more,
        );

    test('selects its text on an indented line, and typing replaces it', () {
      final editing = editor('class A {\n  sn\n}', line: 1, column: 4);

      final session = applyCompletion(
        editing,
        snippet('Center(\n  child: \${0:const Placeholder()},\n)'),
        caret: const LspPosition(line: 1, character: 4),
      );

      expect(session, isNull);
      expect(editing.text, 'class A {\n  Center(\n    child: const Placeholder(),\n  )\n}');
      expect(
        editing.selection,
        const CodeLineSelection(baseIndex: 2, baseOffset: 11, extentIndex: 2, extentOffset: 30),
      );
      expect(editing.selectedText, 'const Placeholder()');

      editing.replaceSelection('x');
      expect(editing.text, 'class A {\n  Center(\n    child: x,\n  )\n}');
    });

    test('selects its text, of two lines too, below an import added above', () {
      final editing = editor('void main() {\n  sn\n}', line: 1, column: 4);

      final session = applyCompletion(
        editing,
        snippet(
          'f(\${0:a\nb});',
          more: <LspTextEdit>[LspTextEdit(range: range(0, 0), newText: "import 'x.dart';\n\n")],
        ),
        caret: const LspPosition(line: 1, character: 4),
      );

      expect(session, isNull);
      expect(editing.text, "import 'x.dart';\n\nvoid main() {\n  f(a\n  b);\n}");
      expect(
        editing.selection,
        const CodeLineSelection(baseIndex: 3, baseOffset: 4, extentIndex: 4, extentOffset: 3),
      );
    });

    test('has a plain caret there without a text', () {
      final editing = editor('sn', line: 0, column: 2);

      final session = applyCompletion(
        editing,
        snippet(r'f($0);'),
        caret: const LspPosition(line: 0, character: 2),
      );

      expect(session, isNull);
      expect(editing.text, 'f();');
      expect(editing.selection, const CodeLineSelection.collapsed(index: 0, offset: 2));
    });
  });
}
