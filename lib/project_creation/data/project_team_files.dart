import 'package:flutter_code_agent/project_creation/models/project_team.dart';
import 'package:flutter_code_agent/project_rules/data/project_rules_files.dart';

/// Where the texts of the team and of the board live in the app's assets.
const String projectTeamRoot = 'assets/project_template/team/';

/// The text of the team's section of `AGENTS.md`.
const String teamSectionAsset = '${projectTeamRoot}agents_section.md';

/// Opens the section of the team in a project's `AGENTS.md`.
const String teamSectionStart = '<!-- flutter_code_agent:team -->';

/// Closes the section of the team in a project's `AGENTS.md`.
const String teamSectionEnd = '<!-- /flutter_code_agent:team -->';

final RegExp _condition = RegExp(r'^<!-- if (no-)?([a-z-]+) -->$');
const String _conditionEnd = '<!-- end -->';

/// The files a project with [roles] gets, and with the [board] its description: the path in the
/// project and the asset its text is made from. Nobody chosen: nothing.
Map<String, String> teamFiles({required Set<TeamRole> roles, required bool board}) =>
    <String, String>{
      for (final role in TeamRole.values)
        if (roles.contains(role))
          '.claude/agents/${role.fileName}.md': '${projectTeamRoot}agents/${role.fileName}.md',
      if (roles.isNotEmpty) 'docs/team.md': '${projectTeamRoot}team.md',
      if (board) 'docs/notion.md': '${projectTeamRoot}notion.md',
    };

/// [template] for a project named [project] with [roles] and maybe a [board].
///
/// The lines between `<!-- if x -->` and `<!-- end -->` stay when `x` holds: `notion` with the
/// board, the name of an agent (`tester`) with that role, `no-` before either for the opposite. The
/// marks go, and no empty lines pile up where something went. `{{project}}` is the name.
///
/// Throws [FormatException] for a condition that is not known or not closed.
String teamText(
  String template, {
  required Set<TeamRole> roles,
  required bool board,
  required String project,
}) {
  final known = <String, bool>{
    'notion': board,
    for (final role in TeamRole.values) role.fileName: roles.contains(role),
  };
  final lines = <String>[];
  String? open;
  var holds = true;
  for (final line in template.split('\n')) {
    if (_condition.firstMatch(line) case final match?) {
      final value = known[match[2]];
      if (value == null || open != null) throw FormatException('Bad condition', line);
      open = line;
      holds = value == (match[1] == null);
    } else if (line == _conditionEnd) {
      open = null;
      holds = true;
    } else if (holds) {
      lines.add(line);
    }
  }
  if (open != null) throw FormatException('The condition is not closed', open);
  return lines.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').replaceAll('{{project}}', project);
}

/// [existing] `AGENTS.md` (`null`: there is none) with the section of the team made from
/// [template] ([teamSectionAsset]); the rest of the file, the section of the rules too, stays.
String agentsMdWithTeam(
  String? existing,
  String template, {
  required Set<TeamRole> roles,
  required bool board,
  required String project,
}) {
  final text = teamText(template, roles: roles, board: board, project: project);
  return agentsMdWithSection(
    existing,
    '$teamSectionStart\n$text$teamSectionEnd\n',
    start: teamSectionStart,
    end: teamSectionEnd,
  );
}
