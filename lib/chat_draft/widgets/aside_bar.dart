import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/composer_note.dart';
import 'package:flutter_code_agent/chat_draft/models/chat_draft.dart';
import 'package:flutter_code_agent/prompt_history/models/earlier_messages.dart';
import 'package:material_ui/material_ui.dart';

/// {@template aside_bar}
/// Above the message field while a message is put aside: its beginning, and a button that brings it
/// back.
/// {@endtemplate}
class AsideBar extends StatelessWidget {
  /// {@macro aside_bar}
  const AsideBar({required this.draft, required this.onBringBack, super.key});

  /// What was put aside.
  final ChatDraft draft;

  /// Puts it into the field; what stands there is put aside instead.
  final VoidCallback onBringBack;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final style = Theme.of(context).textTheme.bodySmall!;
    final text = excerpt(draft.text, '');
    return ComposerNote(
      children: <Widget>[
        Text(localization.asideTitle, style: style.copyWith(color: colors.muted)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text.isEmpty ? localization.asideAttachments : text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(color: colors.text),
          ),
        ),
        Tooltip(
          message: '⌃S',
          child: TextButton(onPressed: onBringBack, child: Text(localization.asideBringBack)),
        ),
      ],
    );
  }
}
