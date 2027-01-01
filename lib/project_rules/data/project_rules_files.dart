import 'package:flutter_code_agent/project_rules/models/project_rule.dart';

/// Opens the app's section in a project's `AGENTS.md`.
const String rulesSectionStart = '<!-- flutter_code_agent:rules -->';

/// Closes the app's section in a project's `AGENTS.md`.
const String rulesSectionEnd = '<!-- /flutter_code_agent:rules -->';

/// The folder of the rules, relative to the project.
const String projectRulesFolder = 'docs/rules';

/// The line that opens the app's section of `AGENTS.md`.
const String _rulesIntro =
    'Before writing or changing code, go through this whole list and read every rule in '
    "`$projectRulesFolder/` that applies to the task. They are this project's conventions:";

/// The name of the rule with the list for a release.
const String _securityRule = 'security';

/// The line below the list when [_securityRule] is in it.
const String _releaseNote =
    'Before a release or a build for users, follow "Before a release" in '
    '`$projectRulesFolder/$_securityRule.md`.';

/// [existing] `AGENTS.md` (`null`: there is none) with the app's section listing [rules]: the
/// section between [rulesSectionStart] and [rulesSectionEnd] is replaced, or added after the text,
/// which stays as it was. The file's own line break (`\r\n` or `\n`) is kept.
String agentsMdWithRules(String? existing, List<ProjectRule> rules) {
  final lineBreak = existing != null && existing.contains('\r\n') ? '\r\n' : '\n';
  final section = <String>[
    rulesSectionStart,
    _rulesIntro,
    '',
    for (final rule in rules) '- `$projectRulesFolder/${rule.name}.md` — ${rule.description}',
    if (rules.any((rule) => rule.name == _securityRule)) ...<String>['', _releaseNote],
    rulesSectionEnd,
    '',
  ].join(lineBreak);
  return agentsMdWithSection(existing, section, start: rulesSectionStart, end: rulesSectionEnd);
}

/// [existing] `AGENTS.md` (`null`: there is none) with [section], which goes from its [start] line to
/// its [end] line and ends with a line break: it replaces the one that is there, or comes after
/// the text, which stays as it was. The file's own line break is kept.
String agentsMdWithSection(
  String? existing,
  String section, {
  required String start,
  required String end,
}) {
  if (existing == null || existing.isEmpty) return section;
  final lineBreak = existing.contains('\r\n') ? '\r\n' : '\n';
  final text = section.replaceAll(RegExp(r'\r?\n'), lineBreak);
  final from = existing.indexOf(start);
  final to = existing.indexOf(end);
  if (from >= 0 && to > from) {
    var after = to + end.length;
    if (existing.startsWith(lineBreak, after)) after += lineBreak.length;
    return existing.replaceRange(from, after, text);
  }
  // One empty line between the file's own text and the section.
  final before = existing.endsWith(lineBreak) ? existing : '$existing$lineBreak';
  return '$before$lineBreak$text';
}

final RegExp _agentsImport = RegExp(r'^\s*@(\./)?AGENTS\.md\s*$', multiLine: true);

/// [existing] `CLAUDE.md` (`null`: there is none) with a line `@AGENTS.md`, unless it already
/// imports `AGENTS.md`.
String claudeMdWithAgents(String? existing) {
  if (existing == null || existing.isEmpty) return '@AGENTS.md\n';
  if (_agentsImport.hasMatch(existing)) return existing;
  final lineBreak = existing.contains('\r\n') ? '\r\n' : '\n';
  final text = existing.endsWith(lineBreak) ? existing : '$existing$lineBreak';
  return '$text$lineBreak@AGENTS.md$lineBreak';
}

final RegExp _frontmatter = RegExp(r'^---\r?\n[\s\S]*?\r?\n---\r?\n(\r?\n)?');

/// [text] of a rule file without its frontmatter.
String ruleBody(String text) => text.replaceFirst(_frontmatter, '');
