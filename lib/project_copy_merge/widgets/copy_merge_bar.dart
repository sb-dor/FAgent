import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/_core/widget/git_error.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/project_copy_merge/controller/project_copy_merge_controller.dart';
import 'package:flutter_code_agent/project_copy_merge/models/copy_merge.dart';
import 'package:flutter_code_agent/project_copy_merge/widgets/copy_merge_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// {@template copy_merge_bar}
/// The branch of a copy, the branch it goes into, how many commits wait, and the button that merges
/// them.
/// {@endtemplate}
class CopyMergeBar extends StatefulWidget {
  /// {@macro copy_merge_bar}
  const CopyMergeBar({
    required this.copyId,
    required this.changes,
    required this.onMerged,
    required this.onAskAgent,
    super.key,
  });

  /// `projects.id` of the copy.
  final int copyId;

  /// The repository of the copy; the bar looks again each time it was read.
  final GitChanges changes;

  /// Called with the branch the commits went into.
  final ValueChanged<String> onMerged;

  /// Puts a text into the draft of the chat; `null` without a chat.
  final ValueChanged<String>? onAskAgent;

  @override
  State<CopyMergeBar> createState() => _CopyMergeBarState();
}

class _CopyMergeBarState extends State<CopyMergeBar> {
  late final ProjectCopyMergeController _controller;

  @override
  void initState() {
    super.initState();
    _controller = ProjectCopyMergeController(
      repository: Dependencies.of(context).projectCopyMergeRepository,
      copyId: widget.copyId,
    )..look();
  }

  @override
  void didUpdateWidget(CopyMergeBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.changes, widget.changes)) _controller.look();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final branch = await CopyMergeDialog.show(
      context,
      copyId: widget.copyId,
      onAskAgent: widget.onAskAgent,
    );
    if (!mounted) return;
    // Also without a merge: the dialog may have found something else than the bar shows.
    _controller.look();
    if (branch != null) widget.onMerged(branch);
  }

  /// Why there is nothing to merge.
  String? _reason(CopyMerge? merge) {
    final localization = Localization.of(context);
    return switch (merge) {
      null => null,
      CopyMerge(into: null) => localization.copyMergeDetached,
      CopyMerge(branch: null) => localization.copyMergeCopyDetached,
      CopyMerge(count: 0, uncommitted: > 0) => localization.copyMergeCommitFirst,
      CopyMerge(count: 0) => localization.copyMergeNothing,
      _ => null,
    };
  }

  @override
  Widget build(
    BuildContext context,
  ) => StateConsumer<ProjectCopyMergeController, ProjectCopyMergeState>(
    controller: _controller,
    builder: (context, state, _) {
      final localization = Localization.of(context);
      final colors = context.colors;
      if (state case ProjectCopyMerge$ErrorState(:final error)) {
        return Padding(
          padding: const EdgeInsets.all(12),
          child: GitError(title: localization.changesGitFailed, error: error),
        );
      }
      final merge = switch (state) {
        ProjectCopyMerge$SeenState(:final merge) => merge,
        _ => null,
      };
      final into = merge?.into;
      final hasWork = merge?.hasWork ?? false;
      final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.muted);
      final mono = AppText.mono(context, size: 12);
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: <Widget>[
            Icon(Icons.call_split, size: 14, color: colors.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(
                      text: merge?.branch ?? widget.changes.branch ?? localization.gitDetachedHead,
                      style: mono,
                    ),
                    if (merge != null) ...<InlineSpan>[
                      const TextSpan(text: '  →  '),
                      TextSpan(text: into ?? localization.gitDetachedHead, style: mono),
                      if (hasWork) TextSpan(text: '  ·  ${localization.pushCommits(merge.count)}'),
                    ],
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small,
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: _reason(merge) ?? '',
              child: CompactButton(
                icon: Icons.call_merge,
                label: into == null
                    ? localization.copyMergeActionDetached
                    : localization.copyMergeAction(into),
                onPressed: hasWork ? _ask : null,
              ),
            ),
          ],
        ),
      );
    },
  );
}
