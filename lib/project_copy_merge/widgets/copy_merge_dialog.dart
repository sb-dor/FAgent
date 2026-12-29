import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/git_error.dart';
import 'package:flutter_code_agent/git_changes/widgets/commit_subjects.dart';
import 'package:flutter_code_agent/git_changes/widgets/git_place_row.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/project_copy_merge/controller/project_copy_merge_controller.dart';
import 'package:flutter_code_agent/project_copy_merge/models/copy_merge.dart';
import 'package:flutter_code_agent/project_copy_merge/models/merge_request.dart';
import 'package:material_ui/material_ui.dart';

/// {@template copy_merge_dialog}
/// Shows which commits of a copy go into which branch of the project and merges them, or says what
/// is in the way.
/// {@endtemplate}
class CopyMergeDialog extends StatefulWidget {
  /// {@macro copy_merge_dialog}
  const CopyMergeDialog({required this.copyId, required this.onAskAgent, super.key});

  /// Shows the dialog for the copy [copyId]. Completes with the branch the commits went into, or
  /// `null` when nothing was merged.
  static Future<String?> show(
    BuildContext context, {
    required int copyId,
    required ValueChanged<String>? onAskAgent,
  }) => showDialog<String>(
    context: context,
    builder: (context) => CopyMergeDialog(copyId: copyId, onAskAgent: onAskAgent),
  );

  /// `projects.id` of the copy.
  final int copyId;

  /// Puts a text into the draft of the chat; `null` without a chat.
  final ValueChanged<String>? onAskAgent;

  @override
  State<CopyMergeDialog> createState() => _CopyMergeDialogState();
}

class _CopyMergeDialogState extends State<CopyMergeDialog> {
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
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _askAgent(CopyMerge merge) {
    widget.onAskAgent?.call(mergeRequest(merge.into!, merge.conflicts));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) =>
      StateConsumer<ProjectCopyMergeController, ProjectCopyMergeState>(
        controller: _controller,
        listener: (context, controller, previous, current) {
          if (current case ProjectCopyMerge$CompletedState(:final merge)) {
            Navigator.pop(context, merge.into);
          }
        },
        builder: (context, state, _) {
          final localization = Localization.of(context);
          final isRunning = state is ProjectCopyMerge$InProgressState;
          final merge = switch (state) {
            ProjectCopyMerge$SeenState(:final merge) ||
            ProjectCopyMerge$InProgressState(:final merge) ||
            ProjectCopyMerge$CompletedState(:final merge) => merge,
            _ => null,
          };
          final into = merge?.into;
          final canAsk = merge != null && merge.conflicts.isNotEmpty && widget.onAskAgent != null;
          return PopScope(
            canPop: !isRunning,
            child: AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
              title: Text(
                into == null
                    ? localization.copyMergeActionDetached
                    : localization.copyMergeTitle(into),
              ),
              content: SizedBox(
                width: 480,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (merge != null) _CopyMergeBody(merge: merge),
                      if (state case ProjectCopyMerge$SeenState(hasMoved: true))
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            localization.copyMergeMoved,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: context.colors.warn),
                          ),
                        ),
                      if (state
                          case ProjectCopyMerge$SeenState(:final error?) ||
                              ProjectCopyMerge$ErrorState(:final error?))
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: GitError(title: localization.copyMergeFailed, error: error),
                        ),
                      if (isRunning || state is ProjectCopyMerge$InitialState)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: LinearProgressIndicator(),
                        ),
                    ],
                  ),
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: isRunning ? _controller.cancel : () => Navigator.pop(context),
                  child: Text(localization.cancel),
                ),
                if (canAsk)
                  FilledButton(
                    onPressed: () => _askAgent(merge),
                    child: Text(localization.commitAskAgent),
                  )
                else
                  FilledButton(
                    onPressed: !isRunning && (merge?.isReady ?? false) ? _controller.merge : null,
                    child: Text(
                      into == null
                          ? localization.copyMergeActionDetached
                          : localization.copyMergeAction(into),
                    ),
                  ),
              ],
            ),
          );
        },
      );
}

/// The two branches, the commits, and what is in the way of them.
class _CopyMergeBody extends StatelessWidget {
  const _CopyMergeBody({required this.merge});

  final CopyMerge merge;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final (reason, files) = switch (merge) {
      CopyMerge(into: null) => (localization.copyMergeDetached, const <String>[]),
      CopyMerge(branch: null) => (localization.copyMergeCopyDetached, const <String>[]),
      CopyMerge(:final uncommitted) when uncommitted > 0 => (
        localization.copyMergeUncommitted(uncommitted),
        const <String>[],
      ),
      CopyMerge(:final conflicts) when conflicts.isNotEmpty => (
        localization.copyMergeConflicts,
        conflicts,
      ),
      CopyMerge(:final inTheWay) when inTheWay.isNotEmpty => (
        localization.copyMergeInTheWay,
        inTheWay,
      ),
      _ => (null, const <String>[]),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GitPlaceRow(
          label: localization.pushBranch,
          value: merge.branch ?? localization.gitDetachedHead,
        ),
        GitPlaceRow(
          label: localization.copyMergeInto,
          value: merge.into ?? localization.gitDetachedHead,
        ),
        const SizedBox(height: 12),
        CommitSubjects(subjects: merge.subjects, count: merge.count),
        if (reason != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              reason,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.warn),
            ),
          ),
        if (files.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 160),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 4),
              child: SelectableText(files.join('\n'), style: AppText.mono(context, size: 12)),
            ),
          ),
      ],
    );
  }
}
