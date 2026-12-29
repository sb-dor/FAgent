import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:material_ui/material_ui.dart';

/// {@template project_copy_gone}
/// In place of the composer: the folder the chat worked in is not there any more.
/// {@endtemplate}
class ProjectCopyGone extends StatelessWidget {
  /// {@macro project_copy_gone}
  const ProjectCopyGone({required this.onDelete, super.key});

  /// Asks, then deletes the chat.
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.warnSoft,
        borderRadius: BorderRadius.circular(AppRadius.medium),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.call_split, size: 16, color: colors.warn),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  localization.copyGoneTitle,
                  style: textTheme.titleSmall?.copyWith(color: colors.text),
                ),
                Text(
                  localization.copyGoneHint,
                  style: textTheme.bodySmall?.copyWith(color: colors.text),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          CompactButton(label: localization.copyGoneDelete, onPressed: onDelete),
        ],
      ),
    );
  }
}
