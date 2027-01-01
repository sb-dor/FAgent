import 'dart:io';

import 'package:flutter_code_agent/project_creation/data/project_team_files.dart';
import 'package:flutter_code_agent/project_creation/models/project_team.dart';
import 'package:flutter_code_agent/project_rules/data/project_rules_files.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every set of roles the form can give, with the board and without it.
Iterable<({Set<TeamRole> roles, bool board})> combinations() sync* {
  for (var bits = 1; bits < 1 << TeamRole.values.length; bits++) {
    final roles = <TeamRole>{
      for (final role in TeamRole.values)
        if (bits & (1 << role.index) != 0) role,
    };
    if (!roles.any((role) => role.needsBoard)) yield (roles: roles, board: false);
    if (roles.contains(TeamRole.productOwner)) yield (roles: roles, board: true);
  }
}

String template(String path) => File(path).readAsStringSync();

void main() {
  group('the conditions of a template', () {
    String text(String template, {bool board = false, Set<TeamRole> roles = const {}}) =>
        teamText(template, roles: roles, board: board, project: 'shop');

    test('the lines of one that holds stay, those of another go, with the marks', () {
      const source =
          'a\n<!-- if notion -->\nb\n<!-- end -->\n<!-- if no-notion -->\nc\n<!-- end -->\nd\n';
      expect(text(source, board: true), 'a\nb\nd\n');
      expect(text(source), 'a\nc\nd\n');
    });

    test('a role can be one', () {
      const source =
          '<!-- if tester -->\nt\n<!-- end -->\n<!-- if no-tester -->\nn\n<!-- end -->\n';
      expect(text(source, roles: {TeamRole.tester}), 't\n');
      expect(text(source), 'n\n');
    });

    test('what goes leaves no gap', () {
      expect(text('a\n\n<!-- if notion -->\nb\n\n<!-- end -->\nc\n'), 'a\n\nc\n');
      expect(text('a\n<!-- if notion -->\n\nb\n<!-- end -->\n'), 'a\n');
    });

    test('the name of the project is put in', () {
      expect(text('{{project}}: {{project}}\n'), 'shop: shop\n');
    });

    test('an unknown condition is a mistake in the template', () {
      expect(() => text('<!-- if nothing -->\na\n<!-- end -->\n'), throwsFormatException);
      expect(() => text('<!-- if notion -->\na\n'), throwsFormatException);
    });
  });

  test('a team has the files of its roles and how it works; a board one more', () {
    expect(teamFiles(roles: {TeamRole.developer, TeamRole.codeReviewer}, board: false).keys, [
      '.claude/agents/developer.md',
      '.claude/agents/code-reviewer.md',
      'docs/team.md',
    ]);
    expect(teamFiles(roles: {TeamRole.productOwner}, board: true).keys, [
      '.claude/agents/product-owner.md',
      'docs/team.md',
      'docs/notion.md',
    ]);
    expect(teamFiles(roles: const {}, board: false), isEmpty);
  });

  test('every template is used by some choice', () {
    final used = <String>{
      teamSectionAsset,
      for (final (:roles, :board) in combinations())
        ...teamFiles(roles: roles, board: board).values,
    };
    final files = Directory(projectTeamRoot)
        .listSync(recursive: true)
        .whereType<File>()
        .map((file) => file.path)
        .where((path) => path.endsWith('.md'));
    expect(used, files.toSet());
  });

  for (final (:roles, :board) in combinations()) {
    group('${roles.map((role) => role.fileName).join(', ')}${board ? ' with the board' : ''}:', () {
      final texts = <String, String>{
        for (final MapEntry(:key, :value) in teamFiles(roles: roles, board: board).entries)
          key: teamText(template(value), roles: roles, board: board, project: 'shop'),
        'AGENTS.md': agentsMdWithTeam(
          null,
          template(teamSectionAsset),
          roles: roles,
          board: board,
          project: 'shop',
        ),
      };

      test('nothing of a template is left', () {
        for (final MapEntry(:key, :value) in texts.entries) {
          expect(value, isNot(matches(RegExp(r'\{\{|<!-- (if|end)'))), reason: key);
          expect(value, isNot(contains('\n\n\n')), reason: key);
        }
      });

      test('an agent has its name and a description in one line', () {
        for (final role in roles) {
          final lines = texts['.claude/agents/${role.fileName}.md']!.split('\n');
          expect(lines[0], '---');
          expect(lines[1], 'name: ${role.fileName}');
          expect(lines[2], startsWith('description: '));
          expect(lines[2].substring('description: '.length), isNot(contains(': ')));
          expect(lines.indexOf('---', 1), lessThan(5));
        }
      });

      test('no role is named that the project does not have', () {
        for (final MapEntry(:key, :value) in texts.entries) {
          for (final role in TeamRole.values) {
            if (roles.contains(role)) continue;
            expect(value, isNot(contains('`${role.fileName}`')), reason: '$key: ${role.fileName}');
          }
        }
      });

      test('the files it points to are there', () {
        final link = RegExp(r'docs/(team|notion)\.md');
        for (final MapEntry(:key, :value) in texts.entries) {
          for (final match in link.allMatches(value)) {
            expect(texts.keys, contains(match[0]), reason: key);
          }
        }
      });

      if (!board) {
        test('nothing of a board is said', () {
          for (final MapEntry(:key, :value) in texts.entries) {
            expect(
              value,
              isNot(matches(RegExp(r'notion|\bcards?\b|\bboards?\b|[а-яё]', caseSensitive: false))),
              reason: key,
            );
          }
        });
      }

      test('nothing is left of the app the texts come from', () {
        for (final MapEntry(:key, :value) in texts.entries) {
          expect(
            value,
            isNot(
              matches(
                RegExp(
                  r'listener|\bbooks?\b|voice|any-\d|staging|слушател|озвуч|книг',
                  caseSensitive: false,
                ),
              ),
            ),
            reason: key,
          );
        }
      });
    });
  }

  group('AGENTS.md', () {
    final section = template(teamSectionAsset);
    String withTeam(String? existing) => agentsMdWithTeam(
      existing,
      section,
      roles: {TeamRole.developer},
      board: false,
      project: 'shop',
    );

    test('the team stands below the rules, and either can be written again', () {
      final rules = agentsMdWithRules(null, const []);
      final both = withTeam(rules);
      expect(both, startsWith(rules));
      expect(both, contains('`developer`'));
      expect(withTeam(both), both);
      expect(agentsMdWithRules(both, const []), both);
    });

    test('a file with other line breaks keeps them', () {
      final text = withTeam('Ours\r\n');
      expect(text, startsWith('Ours\r\n\r\n<!--'));
      expect(text.replaceAll('\r\n', ''), isNot(contains('\n')));
    });
  });
}
