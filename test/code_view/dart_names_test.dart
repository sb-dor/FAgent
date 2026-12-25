import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:flutter_code_agent/code_view/controller/dart_names.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every name of [text] as `line:column name`, found by asking for each position of it.
List<String> _names(String text) {
  final names = DartNames(text);
  final lines = text.split('\n');
  final found = <String>[];
  for (var line = 0; line < lines.length; line++) {
    LspRange? last;
    for (var column = 0; column <= lines[line].length; column++) {
      final range = names.at(LspPosition(line: line, character: column));
      if (range == null || range == last) continue;
      last = range;
      expect(range.start.line, line);
      expect(range.end.line, line);
      expect(range.start.character, column, reason: 'found from its first character on');
      final name = lines[line].substring(range.start.character, range.end.character);
      found.add('${range.start} $name');
    }
  }
  return found;
}

/// [_names] without the places.
List<String> _words(String text) => <String>[for (final name in _names(text)) name.split(' ').last];

void main() {
  group('names', () {
    test(r'letters, digits, _ and $', () {
      expect(_names(r'Dog dog _x $y a1'), <String>[
        '0:0 Dog',
        '0:4 dog',
        '0:8 _x',
        r'0:11 $y',
        '0:14 a1',
      ]);
    });

    test('the end of a range is excluded', () {
      final names = DartNames('a dog;');
      const range = LspRange(
        start: LspPosition(line: 0, character: 2),
        end: LspPosition(line: 0, character: 5),
      );

      expect(names.at(const LspPosition(line: 0, character: 1)), isNull);
      expect(names.at(const LspPosition(line: 0, character: 2)), range);
      expect(names.at(const LspPosition(line: 0, character: 4)), range);
      expect(names.at(const LspPosition(line: 0, character: 5)), isNull);
    });

    test('a position the text does not have', () {
      final names = DartNames('ab\ncd');

      // Past the end of the first line, not the start of the second.
      expect(names.at(const LspPosition(line: 0, character: 3)), isNull);
      expect(names.at(const LspPosition(line: 2, character: 0)), isNull);
      expect(names.at(const LspPosition(line: 1, character: 9)), isNull);
      expect(names.at(const LspPosition(line: -1, character: 0)), isNull);
      expect(DartNames('').at(const LspPosition(line: 0, character: 0)), isNull);
    });

    test('an emoji before a name counts as two columns', () {
      expect(_names("f('🐶🐶', dog)"), <String>['0:0 f', '0:10 dog']);
    });
  });

  group('no names', () {
    test('reserved words', () {
      expect(_words('class this return void null'), isEmpty);
      expect(_words('Dog.new'), <String>['Dog']);
    });

    test('numbers', () {
      expect(_words('0xFF 1e5 1.5e-3 1_000'), isEmpty);
      expect(_words('1.abs() 0xFF.sign'), <String>['abs', 'sign']);
    });

    test('contextual keywords', () {
      expect(_words('Dog get dog async => await f'), <String>['Dog', 'dog', 'f']);
      expect(_words('[...await dogs]'), <String>['dogs']);
      expect(_words('Function(dynamic, Function) async; yield; sync; operator ==(a)'), <String>[
        'a',
      ]);
    });
    test('comments', () {
      expect(_words('a // dog\nb /// [dog]\nc'), <String>['a', 'b', 'c']);
      expect(_words('a /* dog /* dog */ dog */ b'), <String>['a', 'b']);
      expect(_names('/* a\nb */ c'), <String>['1:5 c']);
      expect(_words('/**/ a /*/ b */ c'), <String>['a', 'c']);
    });

    test('strings', () {
      expect(_words("a 'dog' b"), <String>['a', 'b']);
      expect(_words('a "dog\'" b'), <String>['a', 'b']);
      expect(_names("a '''dog\n'dog' ''dog\n''' b"), <String>['0:0 a', '2:4 b']);
      expect(_names('a """dog\n"dog"\n""" b'), <String>['0:0 a', '2:4 b']);
      expect(_words(r"a r'$dog\' b"), <String>['a', 'b']);
      expect(_words("a r'''\$dog\n\$dog''' b"), <String>['a', 'b']);
      expect(_words("bar'dog' ''dog"), <String>['bar', 'dog']);
      expect(_words(r"'it\'s dog' a"), <String>['a']);
    });
  });

  group('contextual keywords', () {
    test('are names right after a dot', () {
      expect(_words('Theme.of(context)'), <String>['Theme', 'of', 'context']);
      expect(_words('a?.show()..hide()'), <String>['a', 'show', 'hide']);
      expect(_words('a.await b'), <String>['a', 'await', 'b']);
    });

    for (final (text, names) in const <(String, List<String>)>[
      ('final type = 1;', <String>['type']),
      ('type is Foo', <String>['type', 'Foo']),
      ('extension; type x', <String>['extension', 'type', 'x']),
      ('print(part);', <String>['print', 'part']),
      ('base + 1', <String>['base']),
      ('show = true;', <String>['show']),
      ('show == a', <String>['show', 'a']),
      ('get(url)', <String>['get', 'url']),
      ('set <int>(a)', <String>['set', 'int', 'a']),
      ('hide,', <String>['hide']),
      ('base\n  ?.a', <String>['base', 'a']),
      ('extension type Id(int i)', <String>['Id', 'int', 'i']),
      ('extension\n  type Id(int i)', <String>['Id', 'int', 'i']),
      ("part 'a.dart';", <String>[]),
      ("part of 'a';", <String>[]),
      ('base class A', <String>['A']),
      ('int get x => 1;', <String>['int', 'x']),
      ('int f() async => 1;', <String>['int', 'f']),
      ('show => 1', <String>[]),
      ('static int y', <String>['int', 'y']),
      ("import 'a' show B;", <String>['B']),
      ('on Foo catch (e)', <String>['Foo', 'e']),
      ('required this.x', <String>['x']),
      ('late final z', <String>['z']),
      ('late', <String>[]),
      ('when(repo.load())', <String>['when', 'repo', 'load']),
      ('when.isEmpty', <String>['when', 'isEmpty']),
      ('when = 1', <String>['when']),
      ('case A() when !x:', <String>['A', 'x']),
      ('case A() when -x > 0:', <String>['A', 'x']),
      ('case A() when (a || b):', <String>['A', 'a', 'b']),
      ('library;', <String>[]),
      ('library.a', <String>['library', 'a']),
      ('extension<T> on List<T> {', <String>['T', 'List', 'T']),
      ('extension = 1', <String>['extension']),
      ('static Dog of(BuildContext context) {', <String>['Dog', 'of', 'BuildContext', 'context']),
      ('show(context);', <String>['show', 'context']),
      ('void hide() {}', <String>['hide']),
      ('part<int>(a)', <String>['part', 'int', 'a']),
      ('on(a)', <String>['on', 'a']),
      ('export(a)', <String>['export', 'a']),
      ('late(a)', <String>['late', 'a']),
      ('get (a)', <String>['get', 'a']),
      ('base * 2', <String>['base']),
      ('base / 2', <String>['base']),
      ('base /= 2', <String>['base']),
      ('part % 2', <String>['part']),
      ('show & a', <String>['show', 'a']),
      ('show && a', <String>['show', 'a']),
      ('hide || a', <String>['hide', 'a']),
      ('part[0]', <String>['part']),
      ('part [0]', <String>['part']),
      ('when[0]', <String>['when']),
      ('case A() when [1].contains(x):', <String>['A', 'contains', 'x']),
      ('on (int, int) {', <String>['int', 'int']),
      ('required (int, int) p', <String>['int', 'int', 'p']),
      ('external /* x */ int y', <String>['int', 'y']),
      ('late // why', <String>[]),
      ('async(a); await(a); yield(a); sync(a)', <String>['a', 'a', 'a', 'a']),
      ('Function(a); dynamic(a); operator(a)', <String>['a', 'a', 'a']),
      ('b.async(a)', <String>['b', 'async', 'a']),
    ]) {
      test(text.replaceAll('\n', '⏎'), () => expect(_words(text), names));
    }
  });

  group('in strings', () {
    test('an interpolated name', () {
      expect(_names(r"'a $dog b'"), <String>['0:4 dog']);
      expect(_words(r"'$dog$cat'"), <String>['dog', 'cat']);
      expect(_words(r"'$this \$dog $ $1'"), isEmpty);
    });

    test('an interpolated expression', () {
      expect(_words(r"'a ${dog.name} b'"), <String>['dog', 'name']);
      expect(_words(r"'a ${{1: b}.length} c' d"), <String>['b', 'length', 'd']);
      expect(_words(r"'a ${f('c ${b} c')} c' d"), <String>['f', 'b', 'd']);
      expect(_words("'''a \${f(\n  b)}\nc''' d"), <String>['f', 'b', 'd']);
    });
  });

  group('unterminated', () {
    test('a string ends with its line', () {
      expect(_names("a 'abc\ndog"), <String>['0:0 a', '1:0 dog']);
      expect(_names("a 'abc\\\ndog"), <String>['0:0 a', '1:0 dog']);
      expect(_names("a r'abc\ndog"), <String>['0:0 a', '1:0 dog']);
    });

    test('a multi-line string or comment runs to the end', () {
      expect(_words("a '''abc\ndog"), <String>['a']);
      expect(_words('a /* abc\ndog'), <String>['a']);
      expect(_words(r"a 'abc\"), <String>['a']);
      expect(_words(r"a '${"), <String>['a']);
      expect(_words(r"a '$"), <String>['a']);
      expect(_words('a } b'), <String>['a', 'b']);
    });
  });

  group('a named super parameter', () {
    /// Whether each name after `super.` in [text], or the word `super` with [atSuper], is one.
    List<String> namedIn(String text, {bool atSuper = false}) => <String>[
      for (final match in RegExp(r'super\s*\.\s*(\w+)').allMatches(text))
        if (isNamedSuperParameter(text, () {
          final offset = atSuper ? match.start : match.end - match.group(1)!.length;
          final above = text.substring(0, offset).split('\n');
          return LspPosition(line: above.length - 1, character: above.last.length);
        }()))
          match.group(1)!,
    ];

    String inClass(String members) => 'class Sub<T> extends Base with M {\n$members\n}\n';

    test('is in the braces of the parameters of a constructor', () {
      for (final MapEntry(key: member, value: names) in <String, List<String>>{
        'const Wid({super.key, required super.title, super.count = 1});': <String>[
          'key',
          'title',
          'count',
        ],
        'Sub(super.a, [super.b]);': <String>[],
        'Sub(super.a, {super.b});': <String>['b'],
        'Sub.of({int? super.onTap(int x)?, super.key});': <String>['onTap', 'key'],
        'Sub({super.onTap({int? x}), super.key});': <String>['onTap', 'key'],
        'Sub({void Function({int x})? cb, this.m = const {1: "}"}, super.key});': <String>['key'],
        'Sub({@Old("super.") super . key});': <String>['key'],
        '/// It\'s (one.\n  @old\n  @Old("x", y: <int>[1])\n  external const factory Sub({super.key});':
            <String>['key'],
        'final a = 1;\n  Sub({\n    // (a\n    super.key, /* { */\n  }) : b = {1}, super() {}':
            <String>['key'],
        'Sub.a() : b = 1 {}\n  Sub.b({super.key});': <String>['key'],
        'void f() {}\n  Sub({super.key});': <String>['key'],
        "final a = '\${{1}}';\n  Sub({super.key});": <String>['key'],
      }.entries) {
        expect(namedIn(inClass(member)), names, reason: member);
      }
    });

    test('is in the header of a class', () {
      expect(namedIn('class const Pri<T>(super.a, {super.key}) extends B;'), <String>['key']);
      // The server says that the parameter is declared at `super`.
      expect(namedIn('class const Pri(super.a, {super.key});', atSuper: true), <String>['key']);
    });

    test('is not a member in a map or a set', () {
      for (final code in <String>[
        "g({...super.toJson(), 'id': id})",
        "g({'a': x ?? super.name()})",
        'g({if (x) super.name()})',
        'g({super.name})',
        'Sub({super.name})',
        'g(1, {super.name: 1})',
      ]) {
        for (final member in <String>[
          'void f() { $code; }',
          'f() => $code;',
          'late final f = $code;',
          'late final f = x ? {1} : $code;',
          'late final f = h(1) + $code;',
          "late final f = '\${$code}';",
          'Sub(super.a) { $code; }',
          "final a = '\${1}';\n  void f() { $code; }",
        ]) {
          expect(namedIn(inClass(member)), isEmpty, reason: member);
        }
      }
    });

    test('is looked for in unfinished code too', () {
      expect(namedIn('class A { [ ) Sub({super.x'), isEmpty);
      expect(namedIn('class A {\n  Sub({super.x'), <String>['x']);
      expect(namedIn(')]} super.x'), isEmpty);
    });

    test('is not another name, nor in a string, a comment or past the end', () {
      const text = 'class A {\n  A({this.a, int b, xsuper.c}); // ({super.d\n}';
      for (final name in <String>['a,', 'b,', 'c}', 'd']) {
        final above = text.substring(0, text.lastIndexOf(name)).split('\n');
        final position = LspPosition(line: above.length - 1, character: above.last.length);
        expect(isNamedSuperParameter(text, position), isFalse, reason: name);
      }
      expect(isNamedSuperParameter(text, const LspPosition(line: 9, character: 0)), isFalse);
      expect(isNamedSuperParameter('', const LspPosition(line: 0, character: 5)), isFalse);
    });
  });
}
