import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/copy_on_hover.dart';
import 'package:material_ui/material_ui.dart';

/// The commands that connect Claude Code to Notion, for every project of the user. The user runs
/// them: the second one signs in, in the browser.
const List<String> notionCommands = <String>[
  'claude mcp add --transport http --scope user notion https://mcp.notion.com/mcp',
  'claude mcp login notion',
];

/// {@template notion_note}
/// What is left to do after creating a project with a Notion board: the [notionCommands], each to
/// copy or select, and who builds the board. With [openChat] the request waits in the new chat.
/// {@endtemplate}
class NotionNote extends StatelessWidget {
  /// {@macro notion_note}
  const NotionNote({required this.openChat, super.key});

  /// Whether "Open project" opens a chat.
  final bool openChat;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final style = Theme.of(context).textTheme.bodySmall!.copyWith(color: colors.muted);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(localization.newProjectNotionNote, style: style),
          for (final command in notionCommands)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: CopyOnHover(
                text: command,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceAlt,
                    border: Border.all(color: colors.border),
                    borderRadius: BorderRadius.circular(AppRadius.small),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    child: SelectableText(
                      command,
                      style: AppText.mono(context, size: 11).copyWith(color: colors.text),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            openChat
                ? localization.newProjectNotionChatNote
                : localization.newProjectNotionNoChatNote,
            style: style,
          ),
        ],
      ),
    );
  }
}
