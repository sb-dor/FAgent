import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/project_creation/models/project_team.dart';
import 'package:flutter_code_agent/project_creation/widgets/creation_fields.dart';
import 'package:flutter_code_agent/project_creation/widgets/option_chip.dart';
import 'package:material_ui/material_ui.dart';

/// {@template team_field}
/// The team of agents and the Notion board of a new project: two switches, and the roles once there
/// is a team. What goes with what is decided by [TeamChoice]; the line below says why a role
/// cannot be changed.
/// {@endtemplate}
class TeamField extends StatelessWidget {
  /// {@macro team_field}
  const TeamField({required this.choice, required this.onChanged, super.key});

  /// What is chosen.
  final TeamChoice choice;

  /// Called with the new choice.
  final ValueChanged<TeamChoice> onChanged;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    return CreationField(
      label: localization.newProjectTeam,
      messages: <Widget>[
        CreationMessage.hint(
          choice.board
              ? localization.newProjectTeamBoardHint
              : choice.team
              ? localization.newProjectTeamAgentsHint
              : localization.newProjectTeamHint,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 18,
            runSpacing: 4,
            children: <Widget>[
              CreationSwitch(
                key: const ValueKey<String>('new-project-team'),
                label: localization.newProjectTeamAgents,
                value: choice.team,
                onChanged: choice.board ? null : (_) => onChanged(choice.toggleTeam()),
              ),
              CreationSwitch(
                key: const ValueKey<String>('new-project-board'),
                label: localization.newProjectTeamBoard,
                value: choice.board,
                onChanged: (_) => onChanged(choice.toggleBoard()),
              ),
            ],
          ),
          if (choice.team)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final (role, label) in <(TeamRole, String)>[
                    (TeamRole.developer, localization.newProjectRoleDeveloper),
                    (TeamRole.codeReviewer, localization.newProjectRoleCodeReviewer),
                    (TeamRole.tester, localization.newProjectRoleTester),
                    (TeamRole.productOwner, localization.newProjectRoleProductOwner),
                    (TeamRole.designer, localization.newProjectRoleDesigner),
                  ])
                    OptionChip(
                      key: ValueKey<String>('role-${role.fileName}'),
                      label: label,
                      selected: choice.roles.contains(role),
                      enabled: choice.isAvailable(role) && !choice.isLocked(role),
                      onTap: () => onChanged(choice.toggleRole(role)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
