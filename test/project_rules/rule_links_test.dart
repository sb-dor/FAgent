import 'dart:io';

import 'package:flutter_code_agent/project_creation/data/liquid_glass_files.dart';
import 'package:flutter_code_agent/project_creation/data/project_template.dart';
import 'package:flutter_code_agent/project_creation/models/new_project_request.dart';
import 'package:flutter_code_agent/project_rules/data/state_management_rule.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The built-in rules and the files of the template, as a project of each state management package
/// gets them: a link leads to a rule the project has and to a section of it.
void main() {
  final link = RegExp(r'docs/rules/([a-z-]+)\.md');
  final sectionLink = RegExp(r'"([^"]+)"\s+(?:in|of)\s+`?docs/rules/([a-z-]+)\.md');

  for (final ruleName in stateManagementRuleNames) {
    group('a project with the $ruleName rule', () {
      final rules = <String, String>{
        for (final file in Directory('assets/knowledge/rules').listSync().whereType<File>())
          if (p.extension(file.path) == '.md')
            p.basenameWithoutExtension(file.path): linkStateManagementRule(
              file.readAsStringSync(),
              ruleName,
            ),
        // The rule of a project with Liquid Glass; one without it has no word of it in its files
        // (liquid_glass_files_test.dart).
        p.basenameWithoutExtension(liquidGlassRulePath): linkStateManagementRule(
          File(liquidGlassRuleAsset).readAsStringSync(),
          ruleName,
        ),
      }..removeWhere((name, _) => name != ruleName && stateManagementRuleNames.contains(name));
      final files = <String, String>{
        for (final MapEntry(:key, :value) in rules.entries) 'docs/rules/$key.md': value,
        for (final path in <String>[
          ...projectTemplateFiles,
          ...sharedPackageTemplateFiles,
          // What the project gets for its state management, and not for the other one.
          ...stateManagementTemplateFiles(
            StateManagement.values.firstWhere((value) => value.ruleName == ruleName),
          ).keys,
        ])
          path: linkStateManagementRule(
            File('$projectTemplateRoot$path').readAsStringSync(),
            ruleName,
          ),
        for (final path in <String>[
          ...liquidGlassAppFiles.map((path) => '$liquidGlassRoot$path'),
          liquidGlassSwiftAsset,
        ])
          path: File(path).readAsStringSync(),
      };

      test('links only to rules it has', () {
        final broken = <String>[
          for (final MapEntry(:key, :value) in files.entries)
            for (final match in link.allMatches(value))
              if (!rules.containsKey(match[1])) '$key: ${match[0]}',
        ];
        expect(broken, isEmpty);
      });

      test('links only to sections the rules have', () {
        // A title may go on in the next line, of a comment too.
        String oneLine(String text) => text.replaceAll(RegExp(r'\s+(?:///?\s+)?'), ' ');
        final broken = <String>[
          for (final MapEntry(:key, :value) in files.entries)
            for (final match in sectionLink.allMatches(value))
              if (!RegExp(
                '^#+ ${RegExp.escape(oneLine(match[1]!))}\$',
                multiLine: true,
              ).hasMatch(rules[match[2]] ?? ''))
                '$key: ${oneLine(match[0]!)}',
        ];
        expect(broken, isEmpty);
      });
    });
  }

  test('a control project gets the text as it is', () {
    const text = 'see "Testing a controller" in `docs/rules/controllers.md`';
    expect(linkStateManagementRule(text, controlRuleName), text);
  });

  test('a section with another name is found over a line break', () {
    expect(
      linkStateManagementRule(
        'see "Testing a\n  controller" in\n  `docs/rules/controllers.md`',
        blocRuleName,
      ),
      'see "Testing a bloc" in\n  `docs/rules/bloc.md`',
    );
  });
}
