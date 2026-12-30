import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/app_menu.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/_core/widget/selector_chip.dart';
import 'package:flutter_code_agent/agents/widgets/agents_config_widget.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/app_settings/widgets/licenses_dialog.dart';
import 'package:flutter_code_agent/app_settings/widgets/settings_row.dart';
import 'package:flutter_code_agent/snippets/widgets/snippets_settings_rows.dart';
import 'package:material_ui/material_ui.dart';

/// {@template general_settings_section}
/// The "General" section of Settings: the app language, the agent a new chat starts with, whether
/// quitting asks first, notifications, what helps in the editor and the open-source licences.
/// {@endtemplate}
class GeneralSettingsSection extends StatelessWidget {
  /// {@macro general_settings_section}
  const GeneralSettingsSection({super.key});

  static const String _system = 'system';

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final controller = AppSettingsConfigInhWidget.of(context).controller;
    final agents = AgentsConfigInhWidget.of(context).agents;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[controller, agents]),
      builder: (context, _) {
        final settings = controller.settings;
        final current = settings.locale?.languageCode ?? _system;
        final names = <String, String>{
          _system: localization.settingsLanguageSystem,
          'en': localization.settingsLanguageEnglish,
          'ru': localization.settingsLanguageRussian,
        };
        // A default that was removed or cannot start chats: new chats start with Claude.
        final defaultAgent = agents.agents
            .where((agent) => agent.id == settings.defaultAgentId)
            .firstOrNull;
        final defaultUnavailable =
            agents.agents.isNotEmpty && (defaultAgent == null || !defaultAgent.canStartChats);
        return SettingsCard(
          children: <Widget>[
            SettingsRow(
              label: localization.settingsLanguage,
              control: SelectorChip<String>(
                label: names[current] ?? names[_system]!,
                menuWidth: 200,
                sections: <AppMenuSection<String>>[
                  AppMenuSection<String>(
                    items: <AppMenuItem<String>>[
                      for (final MapEntry(:key, :value) in names.entries)
                        AppMenuItem<String>(value: key, title: value, selected: key == current),
                    ],
                  ),
                ],
                onSelected: (code) => controller.update(
                  (s) => code == _system
                      ? s.copyWith(resetLocale: true)
                      : s.copyWith(locale: Locale(code)),
                ),
              ),
            ),
            SettingsRow(
              label: localization.settingsDefaultAgent,
              hint: defaultUnavailable
                  ? localization.agentDefaultUnavailable
                  : localization.settingsDefaultAgentHint,
              control: SelectorChip<String>(
                label:
                    agents.agents
                        .where((agent) => agent.id == settings.defaultAgentId)
                        .firstOrNull
                        ?.name ??
                    settings.defaultAgentId,
                icon: Icons.smart_toy_outlined,
                menuWidth: 240,
                sections: <AppMenuSection<String>>[
                  AppMenuSection<String>(
                    items: <AppMenuItem<String>>[
                      for (final agent in agents.agents)
                        AppMenuItem<String>(
                          value: agent.id,
                          title: agent.name,
                          selected: agent.id == settings.defaultAgentId,
                          enabled: agent.canStartChats,
                        ),
                    ],
                  ),
                ],
                onSelected: (id) => controller.update((s) => s.copyWith(defaultAgentId: id)),
              ),
            ),
            SettingsRow(
              label: localization.settingsQuit,
              hint: localization.settingsQuitHint,
              control: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    localization.settingsQuitAsk,
                    style: Theme.of(context).textTheme.bodySmall!
                        .copyWith(color: context.colors.muted),
                  ),
                  const SizedBox(width: 8),
                  Switch(
                    value: settings.askBeforeQuit,
                    onChanged: (value) =>
                        controller.update((s) => s.copyWith(askBeforeQuit: value)),
                  ),
                ],
              ),
            ),
            SettingsRow(
              label: localization.settingsNotifications,
              hint: localization.settingsNotificationsHint,
              control: Switch(
                value: settings.notifications,
                onChanged: (value) => controller.update((s) => s.copyWith(notifications: value)),
              ),
            ),
            SettingsRow(
              label: localization.settingsKeepAwake,
              hint: localization.settingsKeepAwakeHint,
              control: Switch(
                value: settings.keepAwake,
                onChanged: (value) => controller.update((s) => s.copyWith(keepAwake: value)),
              ),
            ),
            SettingsRow(
              label: localization.settingsPromptSuggestions,
              hint: localization.settingsPromptSuggestionsHint,
              control: Switch(
                value: settings.promptSuggestions,
                onChanged: (value) =>
                    controller.update((s) => s.copyWith(promptSuggestions: value)),
              ),
            ),
            SettingsRow(
              label: localization.settingsFormatOnSave,
              hint: localization.settingsFormatOnSaveHint,
              control: Switch(
                value: settings.formatOnSave,
                onChanged: (value) => controller.update((s) => s.copyWith(formatOnSave: value)),
              ),
            ),
            SettingsRow(
              label: localization.settingsClosingLabels,
              hint: localization.settingsClosingLabelsHint,
              control: Switch(
                value: settings.closingLabels,
                onChanged: (value) => controller.update((s) => s.copyWith(closingLabels: value)),
              ),
            ),
            const BuiltinSnippetsRow(),
            const UserSnippetsRow(),
            SettingsRow(
              label: localization.settingsLicenses,
              control: CompactButton(
                label: localization.settingsOpen,
                onPressed: () => LicensesDialog.show(context),
              ),
            ),
          ],
        );
      },
    );
  }
}
