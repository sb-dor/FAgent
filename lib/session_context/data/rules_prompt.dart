import 'dart:convert';

import 'package:flutter_code_agent/skills/data/frontmatter.dart';
import 'package:flutter_code_agent/skills/models/knowledge_item.dart';

/// The most bytes (UTF-8) of a user rule, a project rule or `AGENTS.md` that go into the prompt.
const int ruleFileLimit = 32 * 1024;

/// The most characters of a skill description that go into the prompt; a longer one is cut and
/// ends with `…`.
const int skillDescriptionLimit = 300;

/// The text of an enabled rule file, with its frontmatter still in place.
typedef RuleText = ({SkillSource source, String name, String text});

/// The name and the description of a skill the agent can load.
typedef SkillSummary = ({String name, String description});

const String _firstLine = 'Later rules override earlier ones.';
const String _truncated = '[truncated]';
const String _agentsHeading = 'AGENTS.md';

/// What the agent of a side chat is told. It is still true for a side chat the user keeps.
const String _aside =
    'This conversation is a copy, made for a question on the side; the original goes on without it. '
    'Answer from what you know and what you can read. Do not change files, and do not run commands '
    'that change anything, unless the user asks for it in this copy. Do not go on with the work of '
    'the original.';
const String _skillsHeading = 'Skills from flutter_code_agent';

/// Builds the rules text that is appended to the system prompt of an agent session.
///
/// The text starts with a line that says later rules win. Then come the [rules], built-in first,
/// then the user's and the project's (the order of [SkillSource], and the order of [rules] within
/// one source), then the project's [agentsMd] and a list of the [skills], each description on one
/// line and cut at [skillDescriptionLimit] characters. A rule becomes a `## <name>` section without
/// its frontmatter.
///
/// Built-in rules go in whole; any other rule and [agentsMd] are cut at [ruleFileLimit] bytes, and
/// the cut is marked with a line `[truncated]`. [agentsMd] is left out when it is blank or when
/// [claudeMd] has a line `@AGENTS.md` (it imports the file itself, so the agent would read it
/// twice). The skills section is left out when [skills] is empty. With [isAside] the last section tells
/// the agent that it answers a side question.
String buildRulesPrompt({
  required List<RuleText> rules,
  required List<SkillSummary> skills,
  String? agentsMd,
  String? claudeMd,
  bool isAside = false,
}) {
  final sections = <String>[_firstLine];
  // `List.sort` is not stable, so the sources are walked one by one.
  for (final source in SkillSource.values) {
    for (final rule in rules.where((rule) => rule.source == source)) {
      sections.add(_section(rule.name, _body(rule.text), limited: source != SkillSource.builtin));
    }
  }
  if (agentsMd != null && agentsMd.trim().isNotEmpty && !_importsAgents(claudeMd)) {
    sections.add(_section(_agentsHeading, agentsMd.trim(), limited: true));
  }
  if (skills.isNotEmpty) {
    sections.add(
      [
        '## $_skillsHeading',
        for (final skill in skills)
          '- ${skill.name} — ${_shorten(skill.description.trim().replaceAll(RegExp(r'\s+'), ' '))}',
      ].join('\n'),
    );
  }
  if (isAside) sections.add(_section('Side question', _aside, limited: false));
  return '${sections.join('\n\n')}\n';
}

String _section(String heading, String body, {required bool limited}) =>
    '## $heading\n${limited ? _limit(body) : body}';

/// [description] cut at [skillDescriptionLimit] characters (whole code points), then `…`.
String _shorten(String description) {
  final runes = description.runes;
  if (runes.length <= skillDescriptionLimit) return description;
  return '${String.fromCharCodes(runes.take(skillDescriptionLimit))}…';
}

/// [text] without its frontmatter; a text with no or a broken header is kept as it is.
String _body(String text) {
  try {
    return (parseFrontmatter(text)?.body ?? text).trim();
  } on FrontmatterException {
    return text.trim();
  }
}

bool _importsAgents(String? claudeMd) =>
    claudeMd != null &&
    const LineSplitter().convert(claudeMd).any((line) => line.trim() == '@AGENTS.md');

/// [text] cut at [ruleFileLimit] bytes (on a character boundary), then the `[truncated]` line.
String _limit(String text) {
  final bytes = utf8.encode(text);
  if (bytes.length <= ruleFileLimit) return text;
  var end = ruleFileLimit;
  // A byte `10xxxxxx` continues a character, so step back to the start of the one that is cut.
  while (end > 0 && bytes[end] & 0xC0 == 0x80) {
    end--;
  }
  return '${utf8.decode(bytes.sublist(0, end))}\n$_truncated';
}
