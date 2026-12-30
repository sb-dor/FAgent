import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/utils/line_diff.dart';
import 'package:flutter_code_agent/_core/widget/empty_state.dart';
import 'package:flutter_code_agent/change_comments/widgets/change_comments_bar.dart';
import 'package:flutter_code_agent/change_comments/widgets/controllers/change_comments_draft.dart';
import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:flutter_code_agent/changes_pane/models/changes_entry.dart';
import 'package:flutter_code_agent/changes_pane/widgets/changes_diffs.dart';
import 'package:flutter_code_agent/changes_pane/widgets/changes_file_list.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/diff_lines_cache.dart';
import 'package:flutter_code_agent/turn_files/models/file_change_kind.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// {@template changes_view}
/// The Changes tab: the changed files on top (at most 40 % of the height, scrolling) and the
/// diffs of the selected file below, with the [commit] between them. Without files it is an empty
/// state.
///
/// The selected file is [selectedPath] when that file is listed, else the first one.
/// {@endtemplate}
class ChangesView extends StatefulWidget {
  /// {@macro changes_view}
  const ChangesView({
    required this.entries,
    required this.projectRoot,
    required this.selectedPath,
    required this.onSelect,
    required this.onOpenFile,
    this.isChecked,
    this.onToggle,
    this.commit,
    this.comments,
    this.onSendComments,
    this.onReview,
    this.onReveal,
    super.key,
  });

  /// Files to list.
  final List<ChangesEntry> entries;

  /// The project folder; paths inside it are shown relative to it.
  final String projectRoot;

  /// Path the user chose, if any.
  final String? selectedPath;

  /// Called with the path of a file the user picked.
  final ValueChanged<String?> onSelect;

  /// Called with the absolute path of a file the user wants to open.
  final ValueChanged<String> onOpenFile;

  /// Whether a file goes into the commit; `null` when nothing can be committed here.
  final bool Function(ChangesEntry entry)? isChecked;

  /// Called when the checkbox of a file is clicked.
  final ValueChanged<ChangesEntry>? onToggle;

  /// What to do with the files: commit, push, pull request.
  final Widget? commit;

  /// What the user says about the lines; `null` without a chat to say it in.
  final ChangeCommentsDraft? comments;

  /// Puts the [comments] into the message; `null` while there is no message field.
  final VoidCallback? onSendComments;

  /// Asks the agent to review the changes; `null` when there is nobody to ask, or nothing to review.
  final VoidCallback? onReview;

  /// Shows the file with an absolute path in Finder.
  final ValueChanged<String>? onReveal;

  @override
  State<ChangesView> createState() => _ChangesViewState();
}

class _ChangesViewState extends State<ChangesView> {
  late final DiffLinesCache _diffLines = DiffLinesCache(
    onReady: () {
      if (mounted) setState(() {});
    },
  );

  @override
  void dispose() {
    _diffLines.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(<Listenable?>[widget.comments]),
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final localization = Localization.of(context);
    final comments = widget.comments;
    final entries = _withCommented(widget.entries, comments);
    final commit = widget.commit;
    if (entries.isEmpty) {
      final empty = EmptyState(
        icon: Icons.difference_outlined,
        title: localization.changesEmpty,
        message: localization.changesEmptyHint,
      );
      return commit == null
          ? empty
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(child: empty),
                Divider(height: 1, color: context.colors.border),
                Padding(padding: const EdgeInsets.all(12), child: commit),
              ],
            );
    }
    final wanted = widget.selectedPath == null ? null : p.normalize(widget.selectedPath!);
    final chosen = entries.firstWhere(
      (entry) => entry.file.path == wanted,
      orElse: () => entries.first,
    );
    final selected = chosen.file;
    final files = <ChangedFile>[for (final entry in entries) entry.file];

    // One cache for every diff, so a streamed chunk does not recompute the unchanged ones.
    final all = <ToolDiffContent>[for (final file in files) ...file.diffs];
    final resolved = _diffLines.resolve(all);
    final lines = <String, List<List<DiffLine>?>>{};
    var offset = 0;
    for (final file in files) {
      lines[file.path] = resolved.sublist(offset, offset += file.diffs.length);
    }
    final counters = <({int added, int removed})?>[
      for (final file in files) _sum(lines[file.path]!),
    ];

    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.4),
            child: ChangesFileList(
              entries: entries,
              counters: counters,
              selected: selected.path,
              projectRoot: widget.projectRoot,
              onSelect: widget.onSelect,
              isChecked: widget.isChecked,
              onToggle: widget.onToggle,
              commentsOf: comments?.countOf,
              onReveal: widget.onReveal,
            ),
          ),
          if (commit != null) ...<Widget>[
            Divider(height: 1, color: context.colors.border),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.45),
              child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: commit),
            ),
          ],
          Divider(height: 1, color: context.colors.border),
          Expanded(
            child: selected.diffs.isEmpty && (comments?.placesIn(selected.path).isEmpty ?? true)
                ? _NoDiff(
                    path: selected.path,
                    title: chosen.ofChat
                        ? localization.changedByCommand
                        : localization.changedElsewhere,
                    canOpen: selected.status != FileChangeKind.deleted.name,
                    onOpenFile: widget.onOpenFile,
                  )
                : ChangesDiffs(file: selected, lines: lines[selected.path]!, comments: comments),
          ),
          if (comments != null &&
              (comments.comments.isNotEmpty || widget.onReview != null)) ...<Widget>[
            Divider(height: 1, color: context.colors.border),
            ChangeCommentsBar(
              count: comments.comments.length,
              onSend: widget.onSendComments,
              onReview: widget.onReview,
            ),
          ],
        ],
      ),
    );
  }
}

/// [entries], and a row for every other file with [comments]: one that was committed or reverted since.
List<ChangesEntry> _withCommented(List<ChangesEntry> entries, ChangeCommentsDraft? comments) {
  final listed = <String>{for (final entry in entries) entry.file.path};
  final gone = <String>{...?comments?.paths}.difference(listed);
  if (gone.isEmpty) return entries;
  return <ChangesEntry>[
    ...entries,
    for (final path in gone)
      ChangesEntry(
        file: ChangedFile(path: path, status: ChangedFile.edited, diffs: const []),
        ofChat: true,
      ),
  ];
}

/// `+N −M` over [diffs]; `null` without any.
({int added, int removed})? _sum(List<List<DiffLine>?> diffs) {
  if (diffs.isEmpty) return null;
  var added = 0;
  var removed = 0;
  for (final lines in diffs) {
    if (lines == null) continue;
    final stats = LineDiff.stats(lines);
    added += stats.added;
    removed += stats.removed;
  }
  return (added: added, removed: removed);
}

/// A file a command or somebody else changed: there is no diff, only the file itself to open.
class _NoDiff extends StatelessWidget {
  const _NoDiff({
    required this.path,
    required this.title,
    required this.canOpen,
    required this.onOpenFile,
  });

  final String path;
  final String title;

  /// A deleted file is not there to open.
  final bool canOpen;
  final ValueChanged<String> onOpenFile;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    // The list and the commit may leave little room.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: EmptyState(
            icon: Icons.terminal,
            title: title,
            actionLabel: canOpen ? localization.openFile : null,
            onAction: canOpen ? () => onOpenFile(path) : null,
          ),
        ),
      ),
    );
  }
}
