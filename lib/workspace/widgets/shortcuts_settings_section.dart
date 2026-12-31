import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/app_settings/widgets/settings_row.dart';
import 'package:material_ui/material_ui.dart';

/// {@template shortcuts_settings_section}
/// The "Keyboard shortcuts" section of Settings: a read-only list of the app's shortcuts.
/// {@endtemplate}
class ShortcutsSettingsSection extends StatelessWidget {
  /// {@macro shortcuts_settings_section}
  const ShortcutsSettingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final shortcuts = <(String label, String keys)>[
      (localization.shortcutNewChat, '⌘N'),
      (localization.shortcutSearchChats, '⌘K'),
      (localization.chatFind, '⌘F'),
      (localization.shortcutCommand, '!'),
      (localization.shortcutOwnMessages, '⌥↑ / ⌥↓'),
      (localization.feedView, '⌃O'),
      (localization.shortcutNextChat, '⌃Tab / ⇧⌃Tab'),
      (localization.sideChat, '⌘;'),
      (localization.codeViewChat, '⌘1'),
      (localization.codeViewBoth, '⌘2'),
      (localization.codeViewCode, '⌘3'),
      (localization.shortcutSidebar, r'⌘\'),
      (localization.shortcutRightPane, '⌘J'),
      (localization.shortcutZoom, '⌘+ / ⌘− / ⌘0'),
      (localization.shortcutSettings, '⌘,'),
      (localization.shortcutList, '⌘/'),
      (localization.shortcutHotReload, '⌘R'),
      (localization.shortcutHotRestart, '⇧⌘R'),
      (localization.shortcutParameterHints, '⇧⌘Space'),
      (localization.shortcutPermissionMode, '⇧Tab / ⇧⌘M'),
      (localization.shortcutModel, '⇧⌘I'),
      (localization.shortcutSentMessages, '↑ / ↓'),
      (localization.shortcutSearchMessages, '⌃R'),
      (localization.shortcutPutAside, '⌃S'),
      (localization.shortcutPermissionCard, '↵ / Esc'),
      (localization.shortcutClose, 'Esc'),
    ];
    return SettingsCard(
      children: <Widget>[
        for (final (label, keys) in shortcuts) _ShortcutRow(label: label, keys: keys),
      ],
    );
  }
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({required this.label, required this.keys});

  final String label;
  final String keys;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: colors.text),
            ),
          ),
          const SizedBox(width: 16),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(AppRadius.small),
              border: Border.all(color: colors.border),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Text(keys, style: AppText.mono(context)),
            ),
          ),
        ],
      ),
    );
  }
}
