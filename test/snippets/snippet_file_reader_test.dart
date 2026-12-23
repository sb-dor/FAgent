import 'package:flutter_code_agent/snippets/models/snippet_file_reader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Matcher fails(int line, SnippetFileProblem problem) => throwsA(
    isA<SnippetFileException>()
        .having((e) => e.line, 'line', line)
        .having((e) => e.problem, 'problem', problem),
  );

  group('reads', () {
    test('a prefix and a body as a text', () {
      final snippets = readSnippetFile(r'''
{"Column": {"prefix": "col", "body": "Column($0)", "description": "Column with children"}}''');

      expect(snippets, hasLength(1));
      expect(snippets.single.prefixes, <String>['col']);
      expect(snippets.single.body, r'Column($0)');
      expect(snippets.single.description, 'Column with children');
    });

    test('a list of prefixes, and the lines of a body joined', () {
      final snippets = readSnippetFile('''
{"Column": {"prefix": ["col", "fcol"], "body": ["Column(", "", ")"]}}''');

      expect(snippets.single.prefixes, <String>['col', 'fcol']);
      expect(snippets.single.body, 'Column(\n\n)');
    });

    test('leading tabs of a line as two spaces each, other tabs as they are', () {
      final snippets = readSnippetFile(r'''
{
  "A": {"prefix": "a", "body": ["a(", "\tb,\t// c", "\t\t$1", ")"]},
  "B": {"prefix": "b", "body": "\tb(\r\n\t\tc\n\n \td)"}
}''');

      expect(snippets.first.body, 'a(\n  b,\t// c\n    \$1\n)');
      expect(snippets.last.body, '  b(\r\n    c\n\n \td)');
    });

    test('the name of the entry as the description when it has none', () {
      final snippets = readSnippetFile('{"My column": {"prefix": "col", "body": "x"}}');

      expect(snippets.single.description, 'My column');
    });

    test('snippets in the order of the file', () {
      final snippets = readSnippetFile('''
{
  "B": {"prefix": "b", "body": "b"},
  "A": {"prefix": "a", "body": "a"}
}''');

      expect(snippets.map((snippet) => snippet.body), <String>['b', 'a']);
    });

    test('line and block comments and trailing commas', () {
      final snippets = readSnippetFile('''
// My snippets
{
  /* a block
     of "two" lines, */
  "Column": { // the "main" one
    "prefix": ["col", /* inside */],
    "body": [
      "Column()", // last
      /* still */
    ],
  },
}
// the end''');

      expect(snippets.single.prefixes, <String>['col']);
      expect(snippets.single.body, 'Column()');
    });

    test('what looks like a comment or a trailing comma in a string as it is', () {
      final snippets = readSnippetFile(r'''
{"Doc": {"prefix": "doc", "body": ["// $1", "/* \" // */", "[1,]", "https://dart.dev"]}}''');

      expect(snippets.single.body, '// \$1\n/* " // */\n[1,]\nhttps://dart.dev');
    });

    test('a group of snippets, but not a group in a group', () {
      final snippets = readSnippetFile('''
{
  "Widgets": {
    "Column": {"prefix": "col", "body": "Column()"},
    "Deeper": {"Row": {"prefix": "row", "body": "Row()"}}
  },
  "Text": {"prefix": "txt", "body": "Text()"}
}''');

      expect(snippets.map((snippet) => snippet.body), <String>['Column()', 'Text()']);
    });

    test('only entries with a prefix and a body', () {
      final snippets = readSnippetFile('''
{
  "No body": {"prefix": "a"},
  "No prefix": {"body": "b"},
  "Empty": {"prefix": ["", " "], "body": "c"},
  "Not a map": 4,
  "Good": {"prefix": "d", "body": "d"}
}''');

      expect(snippets.map((snippet) => snippet.body), <String>['d']);
    });

    test('only entries whose scope names dart or flutter, if they have one', () {
      final snippets = readSnippetFile('''
{
  "Both": {"scope": "flutter, dart", "prefix": "a", "body": "a"},
  "Dart": {"scope": "javascript,dart", "prefix": "b", "body": "b"},
  "Other": {"scope": "javascript, dartish", "prefix": "c", "body": "c"},
  "Empty": {"scope": "", "prefix": "d", "body": "d"}
}''');

      expect(snippets.map((snippet) => snippet.body), <String>['a', 'b', 'd']);
    });

    test('nothing from an empty file and from a file of comments', () {
      expect(readSnippetFile(''), isEmpty);
      expect(readSnippetFile(' \n\n'), isEmpty);
      expect(readSnippetFile('// one\n/* two */\n'), isEmpty);
      expect(readSnippetFile('{\n  // one\n}\n'), isEmpty);
    });
  });

  group('names the problem and its line:', () {
    test('a missing comma, at the line it belongs to', () {
      final text = <String>[
        '// My snippets',
        '{',
        for (var i = 0; i < 4; i++) ...<String>[
          '  "Snippet $i": {',
          '    "prefix": "s$i",',
          '    "body": "s$i"',
          // The third one ends in line 14.
          if (i < 2) '  },' else '  }',
        ],
        '}',
      ].join('\n');

      expect(() => readSnippetFile(text), fails(14, SnippetFileProblem.missingComma));
      expect(
        () => readSnippetFile('{"a": {\n"prefix": "a"\n"body": "b"}}'),
        fails(2, SnippetFileProblem.missingComma),
      );
    });

    test('a missing comma before a comment', () {
      expect(
        () => readSnippetFile('{\n"a": {} // here\n\n/* two\nlines */\n"b": {}\n}'),
        fails(2, SnippetFileProblem.missingComma),
      );
    });

    test('a missing comma in a list and after a number', () {
      expect(
        () => readSnippetFile('{"a": {"body": [\n"one"\n"two"]}}'),
        fails(2, SnippetFileProblem.missingComma),
      );
      expect(() => readSnippetFile('{"a": 1\n"b": 2}'), fails(1, SnippetFileProblem.missingComma));
    });

    test('a missing colon is no missing comma', () {
      expect(() => readSnippetFile('{\n"a" "b"}'), fails(2, SnippetFileProblem.syntax));
      expect(() => readSnippetFile('{"x": 1,\n"a" {}}'), fails(2, SnippetFileProblem.syntax));
    });

    test('a file cut in the middle', () {
      expect(
        () => readSnippetFile('{\n  "a": {\n    "prefix": "a",'),
        fails(3, SnippetFileProblem.unexpectedEnd),
      );
      expect(
        () => readSnippetFile('{\n  "a": {\n    "pref'),
        fails(3, SnippetFileProblem.unexpectedEnd),
      );
      expect(() => readSnippetFile('{\n  "a": {}\n\n'), fails(2, SnippetFileProblem.unexpectedEnd));
    });

    test('a block comment that does not end', () {
      expect(() => readSnippetFile('{\n/* "a": {}\n}'), fails(3, SnippetFileProblem.unexpectedEnd));
    });

    test('anything else', () {
      expect(() => readSnippetFile('{]'), fails(1, SnippetFileProblem.syntax));
      expect(() => readSnippetFile('{\n"a": 1,\n,}'), fails(3, SnippetFileProblem.syntax));
      expect(() => readSnippetFile('{}\n{}'), fails(2, SnippetFileProblem.syntax));
      expect(() => readSnippetFile('[,]'), fails(1, SnippetFileProblem.syntax));
    });

    test('something else than an object', () {
      expect(() => readSnippetFile('\n// a list\n[]'), fails(3, SnippetFileProblem.syntax));
      expect(() => readSnippetFile('null'), fails(1, SnippetFileProblem.syntax));
    });
  });
}
