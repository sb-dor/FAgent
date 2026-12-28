import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:flutter_code_agent/changes_pane/models/changes_entry.dart';
import 'package:flutter_code_agent/changes_pane/widgets/changes_view.dart';
import 'package:flutter_code_agent/commit_creation/controller/commit_controller.dart';
import 'package:flutter_code_agent/commit_creation/models/commit_request.dart';
import 'package:flutter_code_agent/commit_creation/widgets/commit_panel.dart';
import 'package:flutter_code_agent/commit_creation/widgets/controllers/commit_draft.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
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
    ]),
    builder: (context, _) {
      final project = _scope.selectedProject;
      final changes = _scope.gitChangesController.changes;
      final entries = mergeChanges(widget.files.value, changes, projectRoot: project?.path ?? '');
      if (project == null || changes == null) return _view(entries, project);
      final draft = _scope.gitLink.drafts.of(
        projectId: project.id,
        sessionId: _scope.dataController.sessionId,
      );
      return ListenableBuilder(
        listenable: draft,
        builder: (context, _) => _view(entries, project, changes: changes, draft: draft),
      );
    },
  );

  Widget _view(
    List<ChangesEntry> entries,
    Project? project, {
    GitChanges? changes,
    CommitDraft? draft,
  }) {
    final canCommit = draft != null && project != null && changes != null;
    bool isChecked(ChangesEntry entry) => switch (entry.git) {
      final git? => draft!.isSelected(git, ofChat: entry.ofChat),
      null => false,
    };
    final isCommitting = _scope.commitController.state is Commit$InProgressState;
    return ChangesView(
      entries: entries,
      projectRoot: project?.path ?? '',
      selectedPath: _scope.dataController.selectedChangePath,
      onSelect: _scope.dataController.selectChange,
      onOpenFile: (path) => _scope.openInCode(path).ignore(),
      isChecked: canCommit ? isChecked : null,
      onToggle: canCommit && !isCommitting
          ? (entry) => draft.toggle(entry.git!, ofChat: entry.ofChat)
          : null,
      commit: canCommit && entries.any((entry) => entry.git != null)
          ? _commit(entries.where(isChecked).toList(), project, changes, draft)
          : null,
    );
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
