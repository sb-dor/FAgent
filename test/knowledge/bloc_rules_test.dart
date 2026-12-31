import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The rules about where a bloc lives: a widget has the bloc in a field and passes it on, and no
/// example teaches a provider.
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

  test('no example puts a bloc in a provider or reads one from it', () {
    final provider = RegExp(r'BlocProvider|RepositoryProvider|context\.(?:read|watch|select)\b');
    expect(<String>[
      for (final (name, block) in blocks)
        for (final match in provider.allMatches(block)) '$name.md: ${match[0]}',
    ], isEmpty);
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
    expect(bloc, contains('late final _settingsBloc = Dependencies.of(context).settingsBloc;'));
    expect(bloc, contains('_productsBloc.close();'));
  });

  test('dependencies.md says which controllers and blocs are app-wide', () {
    expect(rules['dependencies'], contains('### Which controllers and blocs are app-wide'));
    expect(rules['dependencies'], contains('factory Dependencies.of(BuildContext context)'));
  });
}
