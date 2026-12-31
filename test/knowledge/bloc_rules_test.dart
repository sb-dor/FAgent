import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The rules about where a bloc lives: a widget has the bloc in a field and passes it on, and a
/// provider only hands a screen's own blocs to the widgets below it.
void main() {
  final rules = <String, String>{
    for (final file in Directory('assets/knowledge/rules').listSync().whereType<File>())
      if (p.extension(file.path) == '.md')
        p.basenameWithoutExtension(file.path): file.readAsStringSync(),
  };
  final blocks = <(String, String)>[
    for (final MapEntry(key: name, value: text) in rules.entries)
      for (final match in RegExp(r'```dart\n(.*?)```', dotAll: true).allMatches(text))
        (name, match[1]!),
  ];

  test('a provider of an example only passes on a bloc its widget created', () {
    // `BlocProvider(create: ...)` and `BlocProvider<X>(...)`: a second owner of the bloc.
    final owner = RegExp(
      r'\bBlocProvider(?!\.value\()|RepositoryProvider|context\.(?:watch|select)\b',
    );
    expect(<String>[
      for (final (name, block) in blocks)
        for (final match in owner.allMatches(block)) '$name.md: ${match[0]}',
    ], isEmpty);
    for (final (name, block) in blocks.where((block) => block.$2.contains('BlocProvider'))) {
      expect(block, isNot(contains('MaterialApp')), reason: '$name.md: $block');
      for (final match in RegExp(r'BlocProvider\.value\(value: (\w+)').allMatches(block)) {
        expect(block, contains('${match[1]}.close();'), reason: '$name.md: $block');
      }
    }
  });

  test('every bloc widget of an example names its types and its bloc', () {
    final widget = RegExp(r'\bBloc(?:Builder|Listener|Consumer|Selector)\b(.{0,80})', dotAll: true);
    final uses = <(String, String)>[
      for (final (name, block) in blocks)
        for (final match in widget.allMatches(block)) (name, match[0]!),
    ];
    expect(uses, isNotEmpty);
    for (final (name, use) in uses) {
      expect(use, matches(RegExp(r'^\w+<[^(]+>\(\s*bloc: ')), reason: '$name.md: $use');
    }
  });

  test('bloc.md says where a bloc lives', () {
    final bloc = rules['bloc']!;
    expect(bloc, contains('## Where a bloc lives'));
    expect(bloc, contains('## Several blocs in one screen'));
    expect(bloc, contains('### Connecting two app-wide blocs'));
    expect(bloc, contains('late final _settingsBloc = Dependencies.of(context).settingsBloc;'));
    expect(bloc, contains('_productsBloc.close();'));
  });

  test('dependencies.md says which controllers and blocs are app-wide', () {
    expect(rules['dependencies'], contains('### Which controllers and blocs are app-wide'));
    expect(rules['dependencies'], contains('factory Dependencies.of(BuildContext context)'));
  });
}
