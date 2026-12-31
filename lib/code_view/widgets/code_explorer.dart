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
/// opens the entry in the system's default app, shows it in Finder and copies its path. The file on
/// screen is marked, and a row the [tree] reveals is scrolled into view.
/// {@endtemplate}
class CodeExplorer extends StatefulWidget {
  /// {@macro code_explorer}
  const CodeExplorer({
    required this.tree,
    required this.onOpenFile,
    required this.onOpenExternally,
    this.active,
    this.onReveal,
    this.filesWithErrors,
    super.key,
  });

  /// The files the Dart analysis reports errors in, drawn in the error color.
  final ValueListenable<Set<String>>? filesWithErrors;

  /// The explorer's state.
  final FileTreeController tree;

  /// Absolute path of the file on screen, whose row is marked.
  final String? active;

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
  State<CodeExplorer> createState() => _CodeExplorerState();
}

class _CodeExplorerState extends State<CodeExplorer> {
  /// Above the first row and below the last one.
  static const double _padding = 4;

  final ScrollController _scroll = ScrollController();

  /// The reveal whose row was brought into view: later changes of the tree leave the user's own
  /// scrolling alone.
  FileTreeReveal? _shown;

  @override
  void initState() {
    super.initState();
    widget.tree.addListener(_followReveal);
    _followReveal();
  }

  @override
  void didUpdateWidget(CodeExplorer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.tree, widget.tree)) return;
    oldWidget.tree.removeListener(_followReveal);
    widget.tree.addListener(_followReveal);
    _followReveal();
  }

  @override
  void dispose() {
    widget.tree.removeListener(_followReveal);
    _scroll.dispose();
    super.dispose();
  }

  /// Brings the row of a new reveal into view, once the tree has it: a file made a moment ago gets
  /// its row with the next change on disk.
  void _followReveal() {
    if (_revealedRow == null) return;
    // The list has the rows of this state after the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (_revealedRow case (final reveal, final index)?) {
        _shown = reveal;
        _showRow(index);
      }
    });
  }

  /// The reveal that was not shown yet and the index of its row, when there is one.
  (FileTreeReveal, int)? get _revealedRow {
    if (widget.tree.state case FileTree$LoadedState(:final rows, :final reveal?)
        when !identical(reveal, _shown)) {
      final index = rows.indexWhere((row) => row.node.path == reveal.path);
      if (index >= 0) return (reveal, index);
    }
    return null;
  }

  /// Puts the row at [index] in the middle, unless all of it is in view already.
  void _showRow(int index) {
    final position = _scroll.position;
    final top = _padding + index * CodeExplorer.rowHeight;
    final view = position.viewportDimension;
    if (top >= position.pixels && top + CodeExplorer.rowHeight <= position.pixels + view) return;
    position.jumpTo(
      (top - (view - CodeExplorer.rowHeight) / 2).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.surface,
    child: StateConsumer<FileTreeController, FileTreeState>(
      controller: widget.tree,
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
          valueListenable: widget.filesWithErrors ?? _noErrors,
          builder: (context, errors, _) => ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.symmetric(vertical: _padding),
            itemExtent: CodeExplorer.rowHeight,
            itemCount: rows.length,
            itemBuilder: (context, index) => _Row(
              row: rows[index],
              active: rows[index].node.path == widget.active,
              hasErrors: errors.contains(rows[index].node.path),
              onTap: () {
                final node = rows[index].node;
                node.isDirectory ? widget.tree.toggle(node.path) : widget.onOpenFile(node.path);
              },
              onMenu: (position) {
                final path = rows[index].node.path;
                showPathMenu(
                  context: context,
                  position: position,
                  path: path,
                  root: widget.tree.root,
                  onOpenExternally: () => widget.onOpenExternally(path),
                  onReveal: widget.onReveal == null ? null : () => widget.onReveal!(path),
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
    this.active = false,
    this.hasErrors = false,
  });

  final FileTreeRow row;

  /// Whether this is the file on screen.
  final bool active;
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
    final radius = BorderRadius.circular(AppRadius.small);
    return Semantics(
      selected: active,
      child: Material(
        color: active ? colors.accentSoft : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          onSecondaryTapUp: (details) => onMenu(details.globalPosition),
          borderRadius: radius,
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
                  child: Text(
                    node.name,
                    style: style,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
