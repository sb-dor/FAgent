import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/code_view/controller/completion_merge.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:flutter_code_agent/snippets/models/snippet_template.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SnippetTemplate template(String names, {String of = 'builtin'}) => SnippetTemplate(
    prefixes: names.split(' '),
    description: '$of $names',
    body: 'body of $names',
  );

  SnippetIndex index({List<String> builtin = const [], List<String> user = const []}) =>
      SnippetIndex(
        builtin: builtin.map(template).toList(),
        user: [for (final names in user) template(names, of: 'user')],
      );

  final builtin = index(
    builtin: ['stack', 'staless', 'row', 'wrap', 'image', '@macro', 'doc-image', 'rich'],
  );

  DartCompletion server(String label, [DartCompletionKind kind = DartCompletionKind.classType]) =>
      DartCompletion(label: label, kind: kind, insertText: label, detail: 'server');

  /// The rows as `name`, a snippet of this app as `name*`.
  List<String> rows(String before, List<DartCompletion> answer, SnippetIndex? snippets) => [
    for (final row in mergeCompletions(before: before, line: 0, server: answer, snippets: snippets))
      '${row.label}${row.kind == DartCompletionKind.snippet && row.detail != 'server' ? '*' : ''}',
  ];

  const variable = DartCompletionKind.variable;
  const keyword = DartCompletionKind.keyword;
  const snippet = DartCompletionKind.snippet;

  final table =
      <
        ({
          String name,
          String before,
          List<DartCompletion> server,
          SnippetIndex? snippets,
          List<String> rows,
        })
      >[
        (
          name: 'a snippet named like the word is first',
          before: '  row',
          server: [server('Row'), server('rowCount', variable)],
          snippets: builtin,
          rows: ['row*', 'Row', 'rowCount'],
        ),
        (
          name: 'a variable with exactly that name comes before it',
          before: 'stack',
          server: [server('stack', variable), server('Stack')],
          snippets: builtin,
          rows: ['stack', 'Stack', 'stack*'],
        ),
        (
          name: 'the beginning of a name: between what starts with the word and what contains it',
          before: 'sta',
          server: [server('instance', variable), server('Stack')],
          snippets: builtin,
          rows: ['Stack', 'stack*', 'staless*', 'instance'],
        ),
        (
          name: 'many entries that start with the word: the snippets come after the first four',
          before: 'st',
          server: [
            for (final name in ['Step', 'State', 'Stepper', 'String', 'Stream']) server(name),
            server('stless', snippet),
            server('Stack'),
            server('instance', variable),
          ],
          snippets: index(builtin: ['stl', 'stf'], user: ['stmine']),
          rows: [
            ...['Step', 'State', 'Stepper', 'String'],
            ...['stmine*', 'stl*', 'stf*', 'stless'],
            ...['Stream', 'Stack', 'instance'],
          ],
        ),
        (
          name: "the server's snippets are there also without one of this app",
          before: 'st',
          server: [
            for (final name in ['Step', 'State', 'Stepper', 'String', 'Stream']) server(name),
            server('stless', snippet),
          ],
          snippets: index(),
          rows: ['Step', 'State', 'Stepper', 'String', 'stless', 'Stream'],
        ),
        (
          name: 'one letter leaves them where the server has them',
          before: 's',
          server: [
            for (final name in ['Step', 'State', 'Stepper', 'String', 'Stream']) server(name),
            server('stless', snippet),
          ],
          snippets: builtin,
          rows: ['Step', 'State', 'Stepper', 'String', 'Stream', 'stless'],
        ),
        (
          name: 'a variable with exactly the name of a snippet stays before it, however far down',
          before: 'stack',
          server: [
            for (final name in ['StackFit', 'StackFrame', 'StackTrace', 'Stack', 'StackX'])
              server(name),
            server('stack', variable),
          ],
          snippets: builtin,
          rows: ['StackFit', 'StackFrame', 'StackTrace', 'Stack', 'stack', 'stack*', 'StackX'],
        ),
        (
          name: "a user's snippet hides the server's snippet",
          before: 'stful',
          server: [server('stful', snippet), server('stfulness', variable)],
          snippets: index(user: ['stful']),
          rows: ['stful*', 'stfulness'],
        ),
        (
          name: 'also found by another of its names',
          before: 'stf',
          server: [server('stful', snippet)],
          snippets: index(user: ['stf stful']),
          rows: ['stf*'],
        ),
        (
          name: 'also when the word is too short for snippets, or in the middle of the name',
          before: 's',
          server: [server('stful', snippet), server('String')],
          snippets: index(user: ['stful']),
          rows: ['String'],
        ),
        (
          name: "a built-in snippet does not hide the server's",
          before: 'stful',
          server: [server('stful', snippet)],
          snippets: index(builtin: ['stful']),
          rows: ['stful*', 'stful'],
        ),
        (
          name: "a user's snippet comes before the keyword",
          before: 'if',
          server: [server('if', keyword), server('if', snippet)],
          snippets: index(user: ['if']),
          rows: ['if*', 'if'],
        ),
        (
          name: "a user's snippet does not hide a variable",
          before: 'stful',
          server: [server('stful', variable)],
          snippets: index(user: ['stful']),
          rows: ['stful', 'stful*'],
        ),
        (
          name: 'without snippets the order is the server\'s, a match in the middle last',
          before: 'sta',
          server: [server('instance', variable), server('Stack'), server('int'), server('state')],
          snippets: null,
          rows: ['Stack', 'state', 'instance'],
        ),
        (
          name: 'after a dot everything of the server and nothing else',
          before: 'list.',
          server: [server('add'), server('wrap')],
          snippets: builtin,
          rows: ['add', 'wrap'],
        ),
        (
          name: 'the snippets of a longer word than the identifier come first',
          before: 'doc-im',
          server: [server('import', keyword), server('document', variable)],
          snippets: builtin,
          rows: ['doc-image*', 'import'],
        ),
        (
          name: 'also when one is named exactly like it',
          before: 'inject-html',
          server: [server('html', variable), server('HtmlElement')],
          snippets: index(builtin: ['inject-html-more', 'inject-html']),
          rows: ['inject-html*', 'inject-html-more*', 'html', 'HtmlElement'],
        ),
        (
          name: 'an annotation has the entries of the server after the snippets',
          before: '@m',
          server: [server('mustCallSuper', variable)],
          snippets: builtin,
          rows: ['@macro*', 'mustCallSuper'],
        ),
        for (final before in [
          'list.wrap',
          'list?.wrap',
          "'row",
          '"a row',
          '// row',
          '/// row',
          '/* row',
          'r',
        ])
          (name: 'none for $before', before: before, server: const [], snippets: builtin, rows: []),
        for (final before in [r"'${row", "'a' + row", '/* a */ row', "f('a', row"])
          (
            name: 'offered in $before',
            before: before,
            server: const [],
            snippets: builtin,
            rows: ['row*'],
          ),
      ];

  for (final row in table) {
    test(row.name, () => expect(rows(row.before, row.server, row.snippets), row.rows));
  }

  test('a row has the name, the description, the body and an edit of the whole word', () {
    for (final (before, start, label) in [
      ('  @mac', 2, '@macro'),
      ('  doc-im', 2, 'doc-image'),
      ('a(ro', 2, 'row'),
    ]) {
      final row = mergeCompletions(
        before: before,
        line: 7,
        server: const [],
        snippets: builtin,
      ).single;

      expect(row.label, label);
      expect(row.kind, DartCompletionKind.snippet);
      expect(row.detail, 'builtin $label');
      expect(row.isSnippet, isTrue);
      expect(row.insertText, 'body of $label');
      expect(row.edit!.range.start, LspPosition(line: 7, character: start));
      expect(row.edit!.range.end, LspPosition(line: 7, character: before.length));
    }
  });

  group('insideStringOrComment', () {
    for (final (before, inside) in [
      ('', false),
      ('row', false),
      ("'row", true),
      ("'a' row", false),
      (r"'it\'s row", true),
      (r"r'\' row", false),
      (r"r'${row", true),
      (r"var'\' row", true),
      (r"'${row", false),
      (r"'${row} row", true),
      (r"'${{1: 2}} row", true),
      (r"'${{1: 2} row", false),
      (r"'${a['row", true),
      (r"'${a['b']} row", true),
      (r"'$row", true),
      ("'''a 'b' row", true),
      ("'''a''' row", false),
      ('"it\'s row', true),
      ('"it\'s" row', false),
      ("'http://a' row", false),
      ('a / b row', false),
      ('a // row', true),
      ("a // 'b' row", true),
      ('/* a */ row', false),
      ('/* a /* b */ row', true),
      ('/* a /* b */ c */ row', false),
    ]) {
      test('$before| is ${inside ? 'inside' : 'outside'}', () {
        expect(insideStringOrComment(before), inside);
      });
    }
  });
}
