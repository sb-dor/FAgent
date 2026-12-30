import 'package:control/control.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/path_menu.dart';
import 'package:flutter_code_agent/code_view/controller/file_tree_controller.dart';
import 'package:material_ui/material_ui.dart';

/// {@template code_explorer}
/// The project's folders and files: one flat list of the visible rows, so a folder with thousands
/// of entries scrolls smoothly. A click opens a file or opens and closes a folder; the context menu
/// opens the entry in the system's default app, shows it in Finder and copies its path.
/// {@endtemplate}
class CodeExplorer extends StatelessWidget {
  /// {@macro code_explorer}
  const CodeExplorer({
    required this.tree,
    required this.onOpenFile,
    required this.onOpenExternally,
    this.onReveal,
    this.filesWithErrors,
    super.key,
  });

  /// The files the Dart analysis reports errors in, drawn in the error color.
  final ValueListenable<Set<String>>? filesWithErrors;

  /// The explorer's state.
  final FileTreeController tree;

  /// Called with the absolute path of a clicked file.
  final ValueChanged<String> onOpenFile;

  /// Called with the absolute path chosen in the context menu.
  final ValueChanged<String> onOpenExternally;

  /// Shows the absolute path chosen in the context menu in Finder.
  final ValueChanged<String>? onReveal;

  /// Indent per folder level.
  static const double indent = 12;

  /// Height of a row.
  static const double rowHeight = 24;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.surface,
    child: StateConsumer<FileTreeController, FileTreeState>(
      controller: tree,
      builder: (context, state, _) => switch (state) {
        FileTree$LoadingState() => const SizedBox.shrink(),
        FileTree$MissingState() => Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              Localization.of(context).codeProjectFolderMissing,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.muted),
            ),
          ),
        ),
        FileTree$LoadedState(:final rows) => ValueListenableBuilder<Set<String>>(
          valueListenable: filesWithErrors ?? _noErrors,
          builder: (context, errors, _) => ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemExtent: rowHeight,
            itemCount: rows.length,
            itemBuilder: (context, index) => _Row(
              row: rows[index],
              hasErrors: errors.contains(rows[index].node.path),
              onTap: () {
                final node = rows[index].node;
                node.isDirectory ? tree.toggle(node.path) : onOpenFile(node.path);
              },
              onMenu: (position) {
                final path = rows[index].node.path;
                showPathMenu(
                  context: context,
                  position: position,
                  path: path,
                  root: tree.root,
                  onOpenExternally: () => onOpenExternally(path),
                  onReveal: onReveal == null ? null : () => onReveal!(path),
                ).ignore();
              },
            ),
          ),
        ),
      },
    ),
  );
}

/// No file has errors (the explorer without an analysis).
final ValueListenable<Set<String>> _noErrors = ValueNotifier<Set<String>>(const <String>{});

class _Row extends StatelessWidget {
  const _Row({
    required this.row,
    required this.onTap,
    required this.onMenu,
    this.hasErrors = false,
  });

  final FileTreeRow row;
  final bool hasErrors;
  final VoidCallback onTap;

  /// Called with the global position of a right click.
  final ValueChanged<Offset> onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final node = row.node;
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: hasErrors
          ? colors.danger
          : node.ignored
          ? colors.muted
          : colors.text,
    );
    return InkWell(
      onTap: onTap,
      onSecondaryTapUp: (details) => onMenu(details.globalPosition),
      borderRadius: BorderRadius.circular(AppRadius.small),
      child: Padding(
        padding: EdgeInsets.only(left: 6 + row.depth * CodeExplorer.indent, right: 6),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 16,
              child: node.isDirectory
                  ? Icon(
                      row.expanded ? Icons.expand_more : Icons.chevron_right,
                      size: 14,
                      color: colors.muted,
                    )
                  : null,
            ),
            Icon(
              node.isDirectory
                  ? (row.expanded ? Icons.folder_open_outlined : Icons.folder_outlined)
                  : Icons.description_outlined,
              size: 14,
              color: colors.muted,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(node.name, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}
