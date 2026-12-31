import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/_core/widget/git_error.dart';
import 'package:flutter_code_agent/branch_push/widgets/branch_push_dialog.dart';
import 'package:flutter_code_agent/change_comments/models/change_comments_request.dart';
import 'package:flutter_code_agent/change_comments/models/review_request.dart';
import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:flutter_code_agent/changes_pane/models/changes_entry.dart';
import 'package:flutter_code_agent/changes_pane/widgets/branch_bar.dart';
import 'package:flutter_code_agent/changes_pane/widgets/changes_view.dart';
import 'package:flutter_code_agent/commit_creation/controller/commit_controller.dart';
import 'package:flutter_code_agent/commit_creation/models/commit_request.dart';
import 'package:flutter_code_agent/commit_creation/widgets/commit_panel.dart';
import 'package:flutter_code_agent/commit_creation/widgets/controllers/commit_draft.dart';
import 'package:flutter_code_agent/git_changes/controller/git_changes_controller.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/project_copy_merge/widgets/copy_merge_bar.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/pull_request/widgets/pull_request_dialog.dart';
import 'package:flutter_code_agent/pull_request_status/controller/check_fix_controller.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';
import 'package:flutter_code_agent/pull_request_status/widgets/pull_request_card.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:l/l.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// {@template changes_tab}
/// The Changes tab of the right pane for the open chat: its [files] and the other changed files of
/// the repository, the file chosen in the workspace, opening a file, and committing.
/// {@endtemplate}
class ChangesTab extends StatefulWidget {
  /// {@macro changes_tab}
  const ChangesTab({required this.files, super.key});

  /// The changed files of the open chat.
  final ValueNotifier<List<ChangedFile>> files;

  @override
  State<ChangesTab> createState() => _ChangesTabState();
}

class _ChangesTabState extends State<ChangesTab> {
  late final _scope = WorkspaceConfigInhWidget.of(context);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(<Listenable>[
      widget.files,
      _scope.dataController,
      _scope.gitChangesController,
      _scope.commitController,
      _scope.pullRequestStatusController,
      _scope.checkFixController,
    ]),
    builder: (context, _) {
      final project = _scope.selectedProject;
      final changes = _scope.gitChangesController.changes;
      final entries = mergeChanges(widget.files.value, changes, projectRoot: project?.path ?? '');
      if (project == null || changes == null) {
        return _view(entries, project, footer: _gitFailure());
      }
      if (project.isCopy) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            CopyMergeBar(
              key: ValueKey<int>(project.id),
              copyId: project.id,
              changes: changes,
              onMerged: _onMerged,
              onAskAgent: switch (_scope.dataController.chatHandle.value) {
                final chat? => chat.insertDraft,
                null => null,
              },
            ),
            Divider(height: 1, color: context.colors.border),
            Expanded(child: _committable(entries, project, changes)),
          ],
        );
      }
      return _committable(entries, project, changes);
    },
  );

  Widget _committable(List<ChangesEntry> entries, Project project, GitChanges changes) {
    final draft = _scope.gitLink.drafts.of(
      projectId: project.id,
      sessionId: _scope.dataController.sessionId,
    );
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) => _view(entries, project, changes: changes, draft: draft),
    );
  }

  void _onMerged(String branch) {
    _scope.gitLink.refresh();
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(Localization.of(context).copyMergeDone(branch))));
  }

  Widget _view(
    List<ChangesEntry> entries,
    Project? project, {
    GitChanges? changes,
    CommitDraft? draft,
    Widget? footer,
  }) {
    final canCommit = draft != null && project != null && changes != null;
    bool isChecked(ChangesEntry entry) => switch (entry.git) {
      final git? => draft!.isSelected(git, ofChat: entry.ofChat),
      null => false,
    };
    final isCommitting = _scope.commitController.state is Commit$InProgressState;
    final sessionId = _scope.dataController.sessionId;
    final comments = sessionId == null ? null : _scope.changeComments.of(sessionId);
    final chat = _scope.dataController.chatHandle.value;
    return ChangesView(
      entries: entries,
      projectRoot: project?.path ?? '',
      selectedPath: _scope.dataController.selectedChangePath,
      onSelect: _scope.dataController.selectChange,
      onOpenFile: (path) => _scope.openInCode(path).ignore(),
      onReveal: (path) => _scope.revealPath(path).ignore(),
      isChecked: canCommit ? isChecked : null,
      onToggle: canCommit && !isCommitting
          ? (entry) => draft.toggle(entry.git!, ofChat: entry.ofChat)
          : null,
      commit: canCommit
          ? _footer(
              project,
              changes,
              draft,
              canCommit: entries.any((entry) => entry.git != null),
              selected: entries.where(isChecked).toList(),
            )
          : footer,
      comments: comments,
      onSendComments: comments == null || chat == null
          ? null
          : () => chat.insertDraft(
              changeCommentsRequest(comments.take(), projectRoot: project?.path ?? ''),
            ),
      onReview: chat == null || !entries.any((entry) => entry.file.diffs.isNotEmpty)
          ? null
          : () => chat.insertDraft(reviewRequest),
    );
  }

  /// Why there is nothing to commit with, if git failed.
  Widget? _gitFailure() => switch (_scope.gitChangesController.state) {
    GitChanges$ErrorState(:final error) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        GitError(title: Localization.of(context).changesGitFailed, error: error),
        const SizedBox(height: 8),
        CompactButton(
          label: Localization.of(context).changesRefresh,
          onPressed: _scope.gitLink.refresh,
        ),
      ],
    ),
    _ => null,
  };

  Widget _footer(
    Project project,
    GitChanges changes,
    CommitDraft draft, {
    required bool canCommit,
    required List<ChangesEntry> selected,
  }) {
    final commitState = _scope.gitLink.commitStateOf(draft);
    final isCommitting = commitState is Commit$InProgressState;
    final request = _scope.pullRequestStatusController.status;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (canCommit || isCommitting || commitState is Commit$ErrorState) ...<Widget>[
          _commit(selected, project, changes, draft),
          const SizedBox(height: 8),
        ] else if (commitState case Commit$CompletedState(:final hash)) ...<Widget>[
          Text(
            Localization.of(context).commitDone(hash),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.ok),
          ),
          const SizedBox(height: 4),
        ],
        BranchBar(
          changes: changes,
          onRefresh: _refresh,
          isProposed: request?.state == PullRequestState.open,
          onPush: isCommitting ? null : () => _push(changes),
          onPullRequest: isCommitting ? null : () => _propose(changes),
        ),
        if (request != null) ...<Widget>[
          const SizedBox(height: 8),
          _pullRequest(request, changes, project),
        ],
      ],
    );
  }

  Widget _pullRequest(PullRequestStatus request, GitChanges changes, Project project) {
    final chat = _scope.dataController.chatHandle.value;
    final sessionId = _scope.dataController.sessionId;
    return PullRequestCard(
      key: ValueKey<Uri>(request.url),
      status: request,
      onOpen: (page) => _open(page).ignore(),
      // The work of a copy ends with its pull request; the project itself goes on.
      onArchive: sessionId == null || !project.isCopy
          ? null
          : () => _scope.chatActionsController.archive(sessionId),
      preparing: switch (_scope.checkFixController.state) {
        CheckFix$InProgressState(:final check) => check,
        _ => null,
      },
      onFix: chat == null
          ? null
          : (check) => _scope.checkFixController.prepare(
              changes,
              check,
              number: request.number,
              sessionId: chat.sessionId,
            ),
    );
  }

  Future<void> _open(Uri page) async {
    try {
      await Dependencies.of(context).openUrl(page);
    } on Object catch (error, stackTrace) {
      l.w('Could not open the page of the pull request: $error', stackTrace);
    }
  }

  void _refresh() {
    _scope.gitLink.refresh();
    _scope.pullRequestLink.refresh();
  }

  Future<void> _push(GitChanges changes) async {
    await BranchPushDialog.show(context, changes);
    if (mounted) _scope.gitLink.refresh();
  }

  Future<void> _propose(GitChanges changes) async {
    await PullRequestDialog.show(context, changes);
    // Even without a pull request the branch may be another one, or pushed.
    if (mounted) _refresh();
  }

  Widget _commit(
    List<ChangesEntry> selected,
    Project project,
    GitChanges changes,
    CommitDraft draft,
  ) {
    final files = <GitFile>[for (final entry in selected) entry.git!];
    final chat = _scope.dataController.chatHandle.value;
    return CommitPanel(
      draft: draft,
      files: files,
      state: _scope.gitLink.commitStateOf(draft),
      onCommit: () =>
          _scope.gitLink.commit(draft, root: changes.root, projectId: project.id, files: files),
      onCancel: _scope.commitController.cancel,
      onAskAgent: chat == null
          ? null
          : () => chat.insertDraft(
              commitRequest(<String>[
                for (final entry in selected) p.relative(entry.file.path, from: project.path),
              ]),
            ),
    );
  }
}
