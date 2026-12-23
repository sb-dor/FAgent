import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:flutter_code_agent/snippets/models/snippet_template.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SnippetTemplate template(List<String> prefixes) =>
      SnippetTemplate(prefixes: prefixes, description: prefixes.first, body: prefixes.first);

  SnippetIndex index(
    List<List<String>> builtin, {
    List<List<String>> user = const <List<String>>[],
    bool withBuiltin = true,
  }) => SnippetLibrary(
    builtin: builtin.map(template).toList(),
    user: user.map(template).toList(),
  ).index(builtin: withBuiltin);

  /// The start and the short names found; `null` when nothing is offered.
  (int, List<String>)? find(SnippetIndex index, String before) =>
      switch (index.matchesBefore(before)) {
        (:final start, :final matches) => (start, [for (final match in matches) match.prefix]),
        null => null,
      };

  Matcher finds(int start, List<String> prefixes) => isA<(int, List<String>)>()
      .having((found) => found.$1, 'start', start)
      .having((found) => found.$2, 'prefixes', prefixes);

  group('the word', () {
    test('is what begins a short name, in any case', () {
      final snippets = index([
        ['stack'],
      ]);

      expect(find(snippets, '  sta'), finds(2, ['stack']));
      expect(find(snippets, '  STA'), finds(2, ['stack']));
      expect(find(snippets, 'stack'), finds(0, ['stack']));
      expect(find(snippets, 'child: (sta'), finds(8, ['stack']));
      expect(find(snippets, 'stacks'), isNull);
      expect(find(snippets, 'sta '), isNull);
      expect(find(snippets, ''), isNull);
    });

    test('has two characters at least', () {
      final snippets = index([
        ['stack'],
        ['s'],
        ['@macro'],
      ]);

      expect(find(snippets, 's'), isNull);
      expect(find(snippets, '@'), isNull);
      expect(find(snippets, 'st'), finds(0, ['stack']));
    });

    test('does not begin inside another word', () {
      final snippets = index([
        ['stack'],
        ['цвет'],
      ]);

      expect(find(snippets, 'mysta'), isNull);
      expect(find(snippets, '1sta'), isNull);
      expect(find(snippets, '_sta'), isNull);
      expect(find(snippets, r'$sta'), isNull);
      expect(find(snippets, 'my sta'), finds(3, ['stack']));
      expect(find(snippets, 'x цв'), finds(2, ['цвет']));
      expect(find(snippets, 'перецв'), isNull);
    });

    test('may have other characters, and the longest one wins', () {
      final snippets = index([
        ['image'],
        ['@macro'],
        ['doc-image'],
      ]);

      expect(find(snippets, '@mac'), finds(0, ['@macro']));
      expect(find(snippets, 'doc-im'), finds(0, ['doc-image']));
      expect(find(snippets, 'x-im'), finds(2, ['image']));
    });

    test('begins with a symbol only as the first thing on its line', () {
      final snippets = index([
        ['=='],
        ['@macro'],
      ]);

      expect(find(snippets, '  =='), finds(2, ['==']));
      expect(find(snippets, 'a =='), isNull);
      expect(find(snippets, 'a==='), isNull);
      expect(find(snippets, '/// @mac'), isNull);
    });
  });

  group('the matches', () {
    test('have one per template: the name that is the word, else the first that fits', () {
      final snippets = index([
        ['stateless', 'stl', 'st'],
        ['Row', 'row'],
      ]);

      expect(find(snippets, 'st'), finds(0, ['st']));
      expect(find(snippets, 'stl'), finds(0, ['stl']));
      expect(find(snippets, 'sta'), finds(0, ['stateless']));
      expect(find(snippets, 'row'), finds(0, ['row']));
      expect(find(snippets, 'ro'), finds(0, ['Row']));
    });

    test("come as the exact name, the user's, the order of the file", () {
      final snippets = index(
        [
          ['column'],
          ['col'],
          ['COL'],
          ['collection'],
        ],
        user: [
          ['colors'],
          ['cola'],
        ],
      );

      expect(
        find(snippets, 'col'),
        finds(0, ['col', 'colors', 'cola', 'column', 'COL', 'collection']),
      );
      final matches = snippets.matchesBefore('col')!.matches;
      expect(matches.map((match) => match.user), [false, true, true, false, false, false]);
      expect(matches.first.template.body, 'col');
    });
  });

  group("the user's snippets", () {
    test('take their short names from the built-in ones', () {
      final snippets = index(
        [
          ['stl', 'fstless'],
          ['col'],
        ],
        user: [
          ['stl'],
          ['col', 'mine'],
        ],
      );

      final stl = snippets.matchesBefore('stl')!.matches;
      expect(stl.single.user, isTrue);
      expect(find(snippets, 'fst'), finds(0, ['fstless']));
      final col = snippets.matchesBefore('col')!.matches;
      expect(col.single.user, isTrue);
    });

    test('are all there is without the built-in set', () {
      final snippets = index(
        [
          ['stack'],
        ],
        user: [
          ['stl'],
        ],
        withBuiltin: false,
      );

      expect(find(snippets, 'st'), finds(0, ['stl']));
      expect(find(snippets, 'sta'), isNull);
    });
  });

  test('an index is built once per value of builtin', () {
    final library = SnippetLibrary(
      builtin: [
        template(['stack']),
      ],
    );

    expect(library.index(builtin: true), same(library.index(builtin: true)));
    expect(library.index(builtin: false), same(library.index(builtin: false)));
    expect(library.index(builtin: true), isNot(same(library.index(builtin: false))));
  });
}
