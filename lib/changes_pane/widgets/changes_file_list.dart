import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/path_menu.dart';
import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:flutter_code_agent/changes_pane/models/changes_entry.dart';
import 'package:flutter_code_agent/chat/models/tool_row_label.dart';
import 'package:flutter_code_agent/chat/widgets/tool_path_text.dart';
import 'package:flutter_code_agent/turn_files/models/file_change_kind.dart';
import 'package:flutter_code_agent/turn_files/widgets/file_change_label.dart';
import 'package:material_ui/material_ui.dart';

/// {@template changes_file_list}
/// The files of the Changes tab: name (mono) with its folder (muted), what happened to the file
/// and the `+N −M` of its diffs. The [selected] row is highlighted. The files other than those of
/// the chat follow under a heading.
///
/// With [isChecked] a file that can be committed has a checkbox.
/// {@endtemplate}
class ChangesFileList extends StatelessWidget {
  /// {@macro changes_file_list}
  const ChangesFileList({
    required this.entries,
    required this.counters,
    required this.selected,
    required this.projectRoot,
    required this.onSelect,
    this.isChecked,
    this.onToggle,
    this.commentsOf,
    this.onReveal,
    super.key,
  });

  /// Files in display order.
  final List<ChangesEntry> entries;

  /// `+N −M` of each of [entries]; `null` for a file without diffs.
  final List<({int added, int removed})?> counters;

  /// Absolute path of the highlighted file.
  final String selected;

  /// Paths inside it are shown relative to it.
  final String projectRoot;

  /// Called with the path of the tapped file.
  final ValueChanged<String> onSelect;

  /// Whether a file goes into the commit; `null` when nothing can be committed here.
  final bool Function(ChangesEntry entry)? isChecked;

  /// Called when the checkbox of a file is clicked; `null` disables them.
  final ValueChanged<ChangesEntry>? onToggle;

  /// How many comments wait on the lines of the file with a path.
  final int Function(String path)? commentsOf;

  /// Shows the file with a path in Finder.
  final ValueChanged<String>? onReveal;

  @override
  Widget build(BuildContext context) {
    final others = entries.indexWhere((entry) => !entry.ofChat);
    return ListView.builder(
      shrinkWrap: true,
      padding: const EdgeInsets.all(8),
      itemCount: entries.length + (others < 0 ? 0 : 1),
      itemBuilder: (context, row) {
        if (row == others) {
          return Padding(
            padding: EdgeInsets.fromLTRB(10, row == 0 ? 2 : 10, 10, 4),
            child: Text(
              Localization.of(context).changesOther,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: context.colors.muted),
            ),
          );
        }
        final index = others < 0 || row < others ? row : row - 1;
        final entry = entries[index];
        return _FileRow(
          entry: entry,
          counter: counters[index],
          comments: commentsOf?.call(entry.file.path) ?? 0,
          selected: entry.file.path == selected,
          projectRoot: projectRoot,
          onTap: () => onSelect(entry.file.path),
          onMenu: (position) => showPathMenu(
            context: context,
            position: position,
            path: entry.file.path,
            root: projectRoot,
            onReveal: onReveal == null || entry.file.status == FileChangeKind.deleted.name
                ? null
                : () => onReveal!(entry.file.path),
          ).ignore(),
          leading: isChecked == null
              ? null
              : _CommitCheckbox(
                  entry: entry,
                  isChecked: isChecked!(entry),
                  onToggle: onToggle == null ? null : () => onToggle!(entry),
                ),
        );
      },
    );
  }
}

/// The checkbox of a file, or why it has none.
class _CommitCheckbox extends StatelessWidget {
  const _CommitCheckbox({required this.entry, required this.isChecked, required this.onToggle});

  final ChangesEntry entry;
  final bool isChecked;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final git = entry.git;
    return SizedBox.square(
      dimension: 28,
      child: git == null || git.isConflict
          ? Tooltip(
              message: git == null
                  ? localization.changesNothingToCommit
                  : localization.changesConflict,
              child: Icon(
                git == null ? Icons.check : Icons.call_split,
                size: 14,
                color: git == null ? colors.muted : colors.danger,
              ),
            )
          : Transform.scale(
              scale: 0.8,
              child: Checkbox(
                value: isChecked,
                onChanged: onToggle == null ? null : (_) => onToggle!(),
                semanticLabel: entry.file.path,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({
    required this.entry,
    required this.counter,
    required this.comments,
    required this.selected,
    required this.projectRoot,
    required this.onTap,
    required this.onMenu,
    required this.leading,
  });

  final ChangesEntry entry;
  final ({int added, int removed})? counter;
  final int comments;
  final bool selected;
  final String projectRoot;
  final VoidCallback onTap;

  /// Called with the global position of a right click.
  final ValueChanged<Offset> onMenu;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final file = entry.file;
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.small);
    final counter = this.counter;
    final kind = file.status == ChangedFile.edited
        ? FileChangeKind.modified
        : FileChangeKind.values.byName(file.status);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? colors.bg : Colors.transparent,
        borderRadius: radius,
        border: Border.all(color: selected ? colors.border : Colors.transparent),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          onSecondaryTapUp: (details) => onMenu(details.globalPosition),
          child: Padding(
            padding: leading == null
                ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
                : const EdgeInsets.fromLTRB(2, 1, 10, 1),
            child: Row(
              children: <Widget>[
                if (leading case final leading?) ...<Widget>[leading, const SizedBox(width: 2)],
                Expanded(
                  child: ToolPathText(
                    label: toolRowLabel(title: '', path: file.path, projectRoot: projectRoot),
                  ),
                ),
                const SizedBox(width: 8),
                if (comments > 0) ...<Widget>[
                  Icon(Icons.mode_comment_outlined, size: 12, color: colors.accent),
                  const SizedBox(width: 3),
                  Text(
                    '$comments',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.accent),
                  ),
                  const SizedBox(width: 8),
                ],
                if (entry.git?.isSecret ?? false) ...<Widget>[
                  Tooltip(
                    message: Localization.of(context).changesLooksSecret,
                    child: Icon(Icons.key, size: 14, color: colors.warn),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  fileChangeLabel(Localization.of(context), kind),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.muted),
                ),
                if (counter != null) ...<Widget>[
                  const SizedBox(width: 8),
                  Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        TextSpan(
                          text: '+${counter.added}',
                          style: TextStyle(color: colors.ok),
                        ),
                        const TextSpan(text: ' '),
                        TextSpan(
                          text: '−${counter.removed}',
                          style: TextStyle(color: colors.danger),
                        ),
                      ],
                    ),
                    style: AppText.mono(context),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
