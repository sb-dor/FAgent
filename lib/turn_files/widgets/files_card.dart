import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:material_ui/material_ui.dart';

/// One line of a [FilesCard]: what happened, to which file.
typedef FilesCardRow = ({String label, String text, Color? color});

/// {@template files_card}
/// A list of files in the feed, collapsed to its [title], with an action below it.
/// {@endtemplate}
class FilesCard extends StatelessWidget {
  /// {@macro files_card}
  const FilesCard({
    required this.icon,
    required this.title,
    required this.rows,
    this.warning,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  /// Icon before the title.
  final IconData icon;

  /// What the collapsed card says.
  final String title;

  /// The files.
  final List<FilesCardRow> rows;

  /// A line under the title in the colour of an error.
  final String? warning;

  /// The text of the button; `null` for a card without one.
  final String? actionLabel;

  /// Called by the button; `null` disables it.
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.border),
        borderRadius: BorderRadius.circular(AppRadius.medium),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              dense: true,
              leading: Icon(icon, size: 18),
              title: Text(title, style: theme.textTheme.bodyMedium),
              subtitle: warning == null
                  ? null
                  : Text(
                      warning!,
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.danger),
                    ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              children: <Widget>[
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: <Widget>[
                        SizedBox(
                          width: 110,
                          child: Text(
                            row.label,
                            style: theme.textTheme.labelSmall?.copyWith(color: row.color),
                          ),
                        ),
                        Expanded(
                          child: SelectableText(
                            row.text,
                            style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'Menlo'),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (actionLabel case final label?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: CompactButton(
                icon: Icons.settings_backup_restore,
                label: label,
                onPressed: onAction,
              ),
            ),
        ],
      ),
    );
  }
}
