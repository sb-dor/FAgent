import 'package:flutter/services.dart';
import 'package:flutter_code_agent/skills/data/builtin_knowledge.dart';
import 'package:flutter_code_agent/skills/data/frontmatter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the app ships its built-in rules and no skills', (tester) async {
    final files = await tester.runAsync(() => AssetBuiltinKnowledge(bundle: rootBundle).load());

    expect(
      files!.keys,
      unorderedEquals(<String>[
        'rules/analytics.md',
        'rules/architecture.md',
        'rules/controllers.md',
        'rules/bloc.md',
        'rules/repositories.md',
        'rules/dependencies.md',
        'rules/widgets.md',
        'rules/testing.md',
        'rules/testing-tools.md',
        'rules/navigation.md',
        'rules/configuration.md',
        'rules/dart.md',
        'rules/localization.md',
        'rules/package-freshness.md',
        'rules/generated-files.md',
        'rules/web.md',
        'rules/security.md',
        'rules/documentation.md',
        'rules/isolates.md',
        'rules/tooling.md',
      ]),
    );

    final rules = files.keys.where((key) => key.startsWith('rules/'));
    for (final key in rules) {
      final fields = parseFrontmatter(files[key]!)?.fields;
      expect(fields, isNotNull, reason: '$key has no frontmatter');
      expect(fields!['name'], key.substring('rules/'.length, key.length - '.md'.length));
      expect(fields['description'], isNotEmpty, reason: key);
    }
  });

  testWidgets('the result is cached', (tester) async {
    final knowledge = AssetBuiltinKnowledge(bundle: rootBundle);
    final first = await tester.runAsync(knowledge.load);
    final second = await tester.runAsync(knowledge.load);
    expect(identical(first, second), isTrue);
  });
}
