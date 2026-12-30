import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:material_ui/material_ui.dart';

/// {@template change_comments_bar}
/// How many comments wait, and the button that puts them into the message.
/// {@endtemplate}
class ChangeCommentsBar extends StatelessWidget {
  /// {@macro change_comments_bar}
  const ChangeCommentsBar({required this.count, required this.onSend, super.key});

  /// The number of comments.
  final int count;

  /// Puts them into the message; `null` while there is no message field.
  final VoidCallback? onSend;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              localization.commentsCount(count),
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.muted),
            ),
          ),
          Tooltip(
            message: localization.commentsToMessageHint,
            child: CompactButton(
              primary: true,
              label: localization.commentsToMessage,
              onPressed: onSend,
            ),
          ),
        ],
      ),
    );
  }
}
