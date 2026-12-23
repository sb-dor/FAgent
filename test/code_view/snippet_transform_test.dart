import 'package:flutter_code_agent/code_view/models/snippet.dart';
import 'package:flutter_code_agent/code_view/models/snippet_transform.dart';
import 'package:flutter_code_agent/code_view/models/snippet_variables.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// The transform written as [source] (`/regex/format/options`), applied to [text].
  String apply(String source, String text) {
    final read = SnippetTransform.read('$source}', 1);
    expect(read, isNotNull, reason: source);
    expect(read!.$2, source.length + 1, reason: 'read up to its }');
    return read.$1.apply(text);
  }

  group('case', () {
    for (final (name, text, expected) in <(String, String, String)>[
      ('upcase', 'user_card', 'USER_CARD'),
      ('downcase', 'User_Card', 'user_card'),
      ('capitalize', 'user_card', 'User_card'),
      ('camelcase', 'user_card', 'userCard'),
      ('camelcase', 'UserCard-two', 'userCardTwo'),
      ('pascalcase', 'user_card', 'UserCard'),
      ('pascalcase', 'user-card two', 'UserCardTwo'),
      ('pascalcase', '__', '__'),
      ('unknown', 'user_card', 'user_card'),
    ]) {
      test('/$name of $text is $expected', () {
        expect(apply('/(.*)/\${1:/$name}/', text), expected);
      });
    }
  });

  group('groups', () {
    test(r'$1 and ${1} put the group in; one that does not exist is empty', () {
      expect(apply(r'/(\w+) (\w+)/$2 ${1}$7/', 'a b'), 'b a');
    });

    test(r'${1:+yes}, ${1:-no} and ${1:?yes:no} ask whether the group has text', () {
      const pattern = r'/^(x)?.*$/';

      expect(apply('$pattern\${1:+yes}/', 'x1'), 'yes');
      expect(apply('$pattern\${1:+yes}/', '1'), '');
      expect(apply('$pattern\${1:-no}/', 'x1'), 'x');
      expect(apply('$pattern\${1:-no}/', '1'), 'no');
      expect(apply('$pattern\${1:?yes:no}/', 'x1'), 'yes');
      expect(apply('$pattern\${1:?yes:no}/', '1'), 'no');
      expect(apply('$pattern\${1:no}/', '1'), 'no');
    });

    test('text the expression does not match stays, unless the format has a "no"', () {
      expect(apply(r'/(\d+)/[$1]/', 'abc'), 'abc');
      expect(apply(r'/(\d+)/${1:-none}/', 'abc'), 'none');
    });
  });

  group('options', () {
    test('without g only the first match is replaced', () {
      expect(apply('/a/b/', 'aaa'), 'baa');
      expect(apply('/a/b/g', 'aaa'), 'bbb');
    });

    test('i ignores the case', () {
      expect(apply('/A/b/', 'aA'), 'ab');
      expect(apply('/A/b/i', 'aA'), 'bA');
      expect(apply('/A/b/gi', 'aA'), 'bb');
    });
  });

  test('a slash, a dollar, a brace and a backslash are written with a backslash', () {
    expect(apply(r'/\//\\\/\$\}/', 'a/b'), r'a\/$}b');
    expect(apply(r'/\./-/', 'a.b'), 'a-b');
    expect(apply(r'/(a)?b/${1:-\}}/', 'b'), '}');
  });

  test('a broken expression leaves the text', () {
    expect(apply('/(/x/', 'main.dart'), 'main.dart');
  });

  test('without its end it is no transform', () {
    expect(SnippetTransform.read('/a', 1), isNull);
    expect(SnippetTransform.read('/a/b', 1), isNull);
    expect(SnippetTransform.read('/a/b/g', 1), isNull);
  });

  group('snippetVariables', () {
    test('names the file, its folder and the date with two digits', () {
      expect(snippetVariables('/app/lib/user_card.dart', DateTime(2026, 3, 7)), <String, String>{
        'TM_FILENAME': 'user_card.dart',
        'TM_FILENAME_BASE': 'user_card',
        'TM_DIRECTORY': '/app/lib',
        'CURRENT_YEAR': '2026',
        'CURRENT_MONTH': '03',
        'CURRENT_DATE': '07',
      });
    });

    test('fills a snippet', () {
      final snippet = Snippet.parse(
        r'// $TM_FILENAME $CURRENT_YEAR-${CURRENT_MONTH}-$CURRENT_DATE',
        variables: snippetVariables('/a/b.g.dart', DateTime(2026, 12, 23)),
      );

      expect(snippet.text, '// b.g.dart 2026-12-23');
    });
  });
}
