import 'package:flutter/painting.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/highlight/code_theme.dart';
import 'package:flutter_code_agent/_core/highlight/code_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

const AppColors _colors = AppColors.dark;

/// The color [part] of [code] gets; `null` when it has no color of its own. [part] must be colored
/// as one piece.
Color? _colorOf(String code, String part, {String language = 'dart', int skip = 0}) {
  final styles = codeThemeStyles(_colors, language: language);
  final tokens = highlightCode(code, language).expand((line) => line);
  final token = tokens.where((token) => token.text.trim() == part).skip(skip).firstOrNull;
  if (token == null) fail('"$part" is not a piece of its own in ${tokens.toList()}');
  return codeStyleOf(styles, token.scope)?.color;
}

void main() {
  group('Dart', () {
    const code = '''
import 'dart:async';

/// The counter.
@immutable
final class Counter extends StatefulWidget {
  const Counter({required this.title, super.key});

  static const int limit = 10;
  final Map<String, _Item?> items;

  Future<void> load(int page) async {
    if (page > limit || !mounted) return;
    final value = await repository.fetch<int>(page, onError: null);
    setState(() => _count += value.length);
  }
}
''';

    test('types, functions and names are colored, not only keywords', () {
      for (final type in <String>[
        'Counter',
        'StatefulWidget',
        'Map',
        'String',
        '_Item',
        'Future',
      ]) {
        expect(_colorOf(code, type), _colors.syntaxType, reason: type);
      }
      expect(_colorOf(code, 'int'), _colors.syntaxType);
      for (final function in <String>['load', 'fetch', 'setState']) {
        expect(_colorOf(code, function), _colors.syntaxFunction, reason: function);
      }
      for (final name in <String>['title', 'items', 'mounted', 'repository', 'onError', '_count']) {
        expect(_colorOf(code, name), _colors.syntaxVariable, reason: name);
      }
      expect(_colorOf(code, '10'), _colors.syntaxNumber);
      expect(_colorOf(code, '@immutable'), _colors.syntaxMeta);
      expect(_colorOf(code, '/// The counter.'), _colors.syntaxComment);
      expect(_colorOf(code, "'dart:async'"), _colors.syntaxString);
    });

    test('control flow has a color of its own', () {
      for (final word in <String>['if', 'return', 'await', 'async']) {
        expect(_colorOf(code, word), _colors.syntaxControl, reason: word);
      }
      for (final word in <String>['import', 'final', 'class', 'const', 'static', 'void', 'null']) {
        expect(_colorOf(code, word), _colors.syntaxKeyword, reason: word);
      }
    });

    test('an interpolation is code inside the string', () {
      const string = r"final a = 'Hi $name, ${items.map((e) { return e; })} left';";
      expect(_colorOf(string, r'$name'), _colors.syntaxVariable);
      expect(_colorOf(string, 'map'), _colors.syntaxFunction);
      expect(_colorOf(string, 'return'), _colors.syntaxControl);
      expect(_colorOf(string, "left'"), _colors.syntaxString);
    });

    test('a word that is a keyword only in its place can be a name', () {
      expect(_colorOf('int get size => 1;', 'get'), _colors.syntaxKeyword);
      expect(_colorOf('http.get(url);', 'get'), _colors.syntaxFunction);
      expect(_colorOf('Row(on: true)', 'on'), _colors.syntaxVariable);
      expect(_colorOf('mixin A on B {}', 'on'), _colors.syntaxControl);
      expect(_colorOf('f(...await x);', 'await'), _colors.syntaxControl);
    });

    test('an unclosed string ends with its line', () {
      expect(_colorOf("final a = 'oops\nfinal b = 1;", 'final', skip: 1), _colors.syntaxKeyword);
    });

    test('a raw and a multi-line string keep what looks like code', () {
      expect(_colorOf(r"final a = r'$x \';", r"r'$x \'"), _colors.syntaxString);
      expect(_colorOf("final a = '''\nclass B {\n''';", 'class B {'), _colors.syntaxString);
    });

    test('nested block comments end together', () {
      expect(_colorOf('/* a /* b */ c */ final x;', 'final'), _colors.syntaxKeyword);
    });
  });

  test('keys of YAML, JSON and XML are colored', () {
    expect(_colorOf('name: app', 'name:', language: 'yaml'), _colors.syntaxKeyword);
    expect(_colorOf('{"name": 1}', '"name"', language: 'json'), _colors.syntaxVariable);
    expect(_colorOf('<a href="x"/>', 'href', language: 'xml'), _colors.syntaxVariable);
    expect(_colorOf('<a href="x"/>', 'a', language: 'xml'), _colors.syntaxKeyword);
  });

  test('names of functions and classes are colored in other languages', () {
    expect(_colorOf('fun load() {}', 'load', language: 'kotlin'), _colors.syntaxFunction);
    expect(_colorOf('class Foo {}', 'Foo', language: 'swift'), _colors.syntaxType);
    expect(_colorOf('load(1);', 'load', language: 'javascript'), _colors.syntaxFunction);
  });

  test('the commands and the options of the shell are colored', () {
    const code =
        'cd app && flutter test --coverage | tee log\nif [ -f a ]; then\n  FOO=1 ./run.sh\nfi';
    for (final command in <String>['cd', 'flutter', 'tee']) {
      expect(_colorOf(code, command, language: 'bash'), _colors.syntaxFunction, reason: command);
    }
    expect(_colorOf(code, '--coverage', language: 'bash'), _colors.syntaxKeyword);
    expect(_colorOf(code, 'if', language: 'bash'), _colors.syntaxKeyword);
    expect(_colorOf(code, 'then', language: 'bash'), _colors.syntaxKeyword);
    expect(
      highlightCode(code, 'bash').expand((line) => line).map((token) => token.text),
      isNot(contains('FOO')),
    );
  });

  test('a changed line of a diff takes its color', () {
    expect(_colorOf('-old\n+new', '+new', language: 'diff'), _colors.ok);
    expect(_colorOf('-old\n+new', '-old', language: 'diff'), _colors.danger);
  });

  test('the lines hold the code as it is', () {
    const code = "a\r\n\nfinal b = '''\n\tc\n''';\n";
    for (final language in <String>['dart', 'plaintext', 'no such language']) {
      final lines = highlightCode(code, language);
      expect(lines.map((line) => line.map((token) => token.text).join()).join('\n'), code);
    }
    expect(highlightCode('', 'dart'), hasLength(1));
  });

  test('very long code is not highlighted', () {
    final code = 'final a = 1;\n' * (maxHighlightedChars ~/ 13 + 1);
    final lines = highlightCode(code, 'dart');
    expect(lines.first.single.scope, isNull);
    expect(lines.map((line) => line.map((token) => token.text).join()).join('\n'), code);
  });
}
