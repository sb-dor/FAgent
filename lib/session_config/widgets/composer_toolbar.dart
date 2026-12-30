import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/app_menu.dart';
import 'package:flutter_code_agent/_core/widget/selector_chip.dart';
import 'package:flutter_code_agent/agents/models/agent_info.dart';
import 'package:flutter_code_agent/session_config/models/config_option.dart';
import 'package:flutter_code_agent/session_config/models/config_roles.dart';
import 'package:flutter_code_agent/session_config/widgets/bypass_confirm_dialog.dart';
import 'package:flutter_code_agent/session_config/widgets/model_menu_footer.dart';
import 'package:flutter_code_agent/skills/models/chat_skills.dart';
import 'package:flutter_code_agent/skills/widgets/chat_skills_chip.dart';
import 'package:material_ui/material_ui.dart';

/// {@template composer_toolbar}
/// The chips under the prompt: attach, agent, model (with effort in its menu), permission
/// mode and any other setting the agent offers, then the skills of the project. The mode is
/// coloured when it acts without asking; choosing `bypassPermissions` asks first.
/// {@endtemplate}
class ComposerToolbar extends StatelessWidget {
  /// {@macro composer_toolbar}
  const ComposerToolbar({
    required this.agentName,
    required this.agentId,
    required this.agents,
    required this.agentLocked,
    required this.options,
    required this.enabled,
    required this.onChanged,
    required this.onAttach,
    required this.onMakeDefault,
    this.onAgentSelected,
    this.place,
    this.chatSkills = ChatSkills.empty,
    this.chatSkillStates = const <String, bool>{},
    this.onToggleChatSkill,
    this.onOpenSkillLibrary,
    this.modeChipKey,
    this.modelChipKey,
    super.key,
  });

  /// Name of the chat's agent.
  final String agentName;

  /// Id of the chat's agent.
  final String agentId;

  /// Every agent the app knows, with where it stands: the chip lists them.
  final List<AgentInfo> agents;

  /// An agent was picked from the chip (before the first message); `null` leaves the chip without
  /// effect.
  final ValueChanged<String>? onAgentSelected;

  /// The chat's agent cannot be changed (any more): a message was sent or is on its way.
  final bool agentLocked;

  /// The chip that says where the chat works, after the one of the agent.
  final Widget? place;

  /// Settings to show; empty until the agent has started.
  final List<ConfigOption> options;

  /// Settings can be changed now.
  final bool enabled;

  /// Called with the option id and the new value.
  final void Function(String configId, Object value) onChanged;

  /// The attach button was pressed.
  final VoidCallback onAttach;

  /// "Make default for new chats" was ticked in the model menu.
  final VoidCallback onMakeDefault;

  /// The skills of the chat's project, for the 🧩 chip.
  final ChatSkills chatSkills;

  /// What this chat changed in its project's skills, by skill id.
  final Map<String, bool> chatSkillStates;

  /// A skill was ticked or cleared in the 🧩 menu; `null` leaves the rows without effect.
  final void Function(ChatSkill skill, {required bool enabled})? onToggleChatSkill;

  /// The skill library was asked for from the 🧩 chip; `null` hides the chip.
  final VoidCallback? onOpenSkillLibrary;

  /// Opens the menu of the mode with [SelectorChipState.open].
  final GlobalKey<SelectorChipState<String>>? modeChipKey;

  /// Opens the menu of the model, which has the effort in it, the same way.
  final GlobalKey<SelectorChipState<String>>? modelChipKey;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final mode = permissionModeOf(options);
    final model = modelOption(options);
    // Without a model chip the effort has no menu to live in and is a chip of its own.
    final effort = model == null ? null : effortOption(options);
    final taken = <ConfigOption?>{mode, model, effort};
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        SelectorChip<String>(label: '＋', tooltip: localization.attach, onPressed: onAttach),
        _agentChip(localization),
        ?place,
        if (options.isEmpty) ...<Widget>[
          SelectorChip<String>(
            label: localization.modelLabel,
            icon: Icons.auto_awesome_outlined,
            tooltip: localization.availableAfterStart,
          ),
          SelectorChip<String>(
            label: localization.modeLabel,
            icon: Icons.shield_outlined,
            tooltip: localization.availableAfterStart,
          ),
        ] else ...<Widget>[
          if (model != null) _modelChip(localization, model, effort),
          if (mode != null) _modeChip(context, mode),
          for (final option in options)
            if (!taken.contains(option)) _otherChip(option),
        ],
        if (onOpenSkillLibrary != null)
          ChatSkillsChip(
            skills: chatSkills,
            chatStates: chatSkillStates,
            onToggle: onToggleChatSkill,
            onOpenLibrary: onOpenSkillLibrary!,
          ),
      ],
    );
  }

  Widget _agentChip(GeneratedLocalization localization) => SelectorChip<String>(
    label: agentName,
    icon: Icons.smart_toy_outlined,
    tooltip: agentLocked ? localization.agentLockedHint : localization.agentLabel,
    sections: agentLocked
        ? null
        : <AppMenuSection<String>>[
            AppMenuSection<String>(
              title: localization.agentLabel,
              items: <AppMenuItem<String>>[
                // The chat's own agent stays on the list even when it is no longer configured.
                if (!agents.any((agent) => agent.id == agentId))
                  AppMenuItem<String>(
                    value: agentId,
                    title: agentName,
                    icon: Icons.smart_toy_outlined,
                    selected: true,
                  ),
                for (final agent in agents) _agentItem(localization, agent),
              ],
            ),
          ],
    onSelected: (id) {
      if (id != agentId) onAgentSelected?.call(id);
    },
  );

  /// A ready, signed-out or still checked agent can be picked; one that is missing or failed is
  /// grey and says why.
  AppMenuItem<String> _agentItem(GeneratedLocalization localization, AgentInfo agent) {
    final subtitle = switch (agent.status) {
      AgentStatus.ready => null,
      AgentStatus.checking => localization.agentStatusChecking,
      AgentStatus.needsLogin => localization.agentStatusNeedsLogin,
      AgentStatus.notInstalled => agent.problem ?? localization.agentStatusNotInstalled,
      AgentStatus.failed => agent.problem ?? localization.agentStatusFailed,
    };
    return AppMenuItem<String>(
      value: agent.id,
      title: agent.name,
      subtitle: subtitle,
      icon: Icons.smart_toy_outlined,
      selected: agent.id == agentId,
      enabled: agent.canStartChats,
    );
  }

  Widget _modelChip(
    GeneratedLocalization localization,
    SelectConfigOption model,
    SelectConfigOption? effort,
  ) => SelectorChip<String>(
    key: modelChipKey,
    label: model.currentName,
    icon: Icons.auto_awesome_outlined,
    tooltip: model.description ?? model.name,
    sections: !enabled
        ? null
        : <AppMenuSection<String>>[
            AppMenuSection<String>(
              title: localization.modelLabel,
              items: <AppMenuItem<String>>[
                for (final choice in model.choices)
                  AppMenuItem<String>(
                    value: choice.value,
                    title: choice.name,
                    subtitle: choice.description,
                    selected: choice.value == model.currentValue,
                  ),
              ],
            ),
          ],
    menuWidth: 360,
    searchable: true,
    footerBuilder: (context, close) => ModelMenuFooter(
      effort: effort,
      onEffort: (value) {
        if (value != effort!.currentValue) onChanged(effort.id, value);
        close(null);
      },
      onMakeDefault: () {
        onMakeDefault();
        close(null);
      },
    ),
    onSelected: (value) => _change(model, value),
  );

  Widget _modeChip(BuildContext context, SelectConfigOption mode) => SelectorChip<String>(
    key: modeChipKey,
    label: mode.currentName,
    icon: Icons.shield_outlined,
    tone: _tone(mode.currentValue),
    tooltip: mode.description ?? mode.name,
    sections: !enabled
        ? null
        : <AppMenuSection<String>>[
            AppMenuSection<String>(
              items: <AppMenuItem<String>>[
                for (final choice in mode.choices)
                  AppMenuItem<String>(
                    value: choice.value,
                    title: choice.name,
                    subtitle: choice.description,
                    icon: _modeIcon(choice.value),
                    tone: _tone(choice.value),
                    selected: choice.value == mode.currentValue,
                  ),
              ],
            ),
          ],
    onSelected: (value) => _selectMode(context, mode, value),
  );

  Widget _otherChip(ConfigOption option) => switch (option) {
    final SelectConfigOption select => SelectorChip<String>(
      label: '${select.name}: ${select.currentName}',
      icon: Icons.tune,
      tooltip: select.description,
      sections: !enabled || select.choices.isEmpty
          ? null
          : <AppMenuSection<String>>[
              AppMenuSection<String>(
                items: <AppMenuItem<String>>[
                  for (final choice in select.choices)
                    AppMenuItem<String>(
                      value: choice.value,
                      title: choice.name,
                      subtitle: choice.description,
                      selected: choice.value == select.currentValue,
                    ),
                ],
              ),
            ],
      onSelected: (value) => _change(select, value),
    ),
    final BooleanConfigOption boolean => SelectorChip<String>(
      label: boolean.name,
      icon: boolean.currentValue ? Icons.check : null,
      tooltip: boolean.description,
      onPressed: enabled ? () => onChanged(boolean.id, !boolean.currentValue) : null,
    ),
    UnknownConfigOption(:final name, :final description) => SelectorChip<String>(
      label: name,
      tooltip: description,
    ),
  };

  void _change(SelectConfigOption option, String value) {
    if (value != option.currentValue) onChanged(option.id, value);
  }

  Future<void> _selectMode(BuildContext context, SelectConfigOption mode, String value) async {
    if (value == mode.currentValue) return;
    if (value == bypassPermissionMode && !await confirmBypass(context)) return;
    onChanged(mode.id, value);
  }

  AppTone _tone(String mode) => switch (mode) {
    bypassPermissionMode => AppTone.danger,
    _ when unattendedPermissionModes.contains(mode) => AppTone.warn,
    _ => AppTone.neutral,
  };

  IconData _modeIcon(String mode) => switch (mode) {
    'acceptEdits' => Icons.edit_outlined,
    'plan' => Icons.checklist_outlined,
    'auto' => Icons.autorenew,
    bypassPermissionMode => Icons.warning_amber_outlined,
    _ => Icons.shield_outlined,
  };
}
