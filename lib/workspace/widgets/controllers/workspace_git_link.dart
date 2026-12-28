import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/commit_creation/controller/commit_controller.dart';
import 'package:flutter_code_agent/commit_creation/widgets/controllers/commit_draft.dart';
import 'package:flutter_code_agent/git_changes/controller/git_changes_controller.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';

/// {@template workspace_git_link}
/// Keeps the state of the selected project's repository fresh, and holds the commits being
/// prepared, as long as the window lives.
///
/// The repository is read again when another project or chat is selected, the open chat ends a
/// turn, a file is saved in the Code view, the window comes back to the front, and a commit ends.
/// {@endtemplate}
class WorkspaceGitLink {
  /// {@macro workspace_git_link}
  ///
  /// [projectRoot] is the folder of the selected project; [projects] notifies when it may change.
  WorkspaceGitLink({
    required this._data,
    required this._changes,
    required this._commit,
    required this._projects,
    required this._savedFiles,
    required this._projectRoot,
  }) {
    _lifecycle = AppLifecycleListener(onResume: refresh);
    _data.addListener(_onSelection);
    _projects.addListener(_onSelection);
    _data.chatHandle.addListener(_onChatHandle);
    _savedFiles.addListener(refresh);
    _commit.addListener(_onCommit);
    _onSelection();
  }

  final WorkspaceDataController _data;
  final GitChangesController _changes;
  final CommitController _commit;
  final Listenable _projects;
  final Listenable _savedFiles;
  final String? Function() _projectRoot;
  late final AppLifecycleListener _lifecycle;

  /// The messages and choices of every chat.
  final CommitDrafts drafts = CommitDrafts();

  (String?, int?)? _selection;
  bool _wasBusy = false;
  bool _wasCommitting = false;

  /// The draft the state of the commit is about.
  CommitDraft? _committed;

  /// Reads the repository again.
  void refresh() {
    if (_projectRoot() case final root?) _changes.load(root);
  }

  /// Commits [files] of the repository [root] with the message of [draft], which starts over once
  /// that is done.
  void commit(
    CommitDraft draft, {
    required String root,
    required int projectId,
    required List<GitFile> files,
  }) {
    if (_commit.isProcessing) return;
    _committed = draft;
    _commit.commit(root, projectId: projectId, files: files, message: draft.message.text.trim());
  }

  /// How the commit of [draft] goes. While another one runs, that is what everybody sees: there is
  /// one at a time.
  CommitState commitStateOf(CommitDraft draft) =>
      identical(draft, _committed) || _commit.state is Commit$InProgressState
      ? _commit.state
      : const CommitState.initial();

  void _onSelection() {
    final selection = (_projectRoot(), _data.sessionId);
    if (selection == _selection) return;
    _selection = selection;
    // A failure waits for the user to come back to its chat.
    if (_commit.state is Commit$CompletedState) _commit.reset();
    selection.$1 == null ? _changes.clear() : refresh();
  }

  void _onChatHandle() {
    final isBusy = _data.chatHandle.value?.view.status.isBusy ?? false;
    if (_wasBusy && !isBusy) refresh();
    _wasBusy = isBusy;
  }

  void _onCommit() {
    switch (_commit.state) {
      case Commit$CompletedState():
        _committed?.clear();
        refresh();
      // A hook may have changed files before it failed.
      case Commit$ErrorState():
        refresh();
      // Cancelled: the same.
      case Commit$InitialState():
        if (_wasCommitting) refresh();
      case Commit$InProgressState():
    }
    _wasCommitting = _commit.state is Commit$InProgressState;
  }

  /// Stops listening. The controllers belong to the window.
  void dispose() {
    _lifecycle.dispose();
    _data.removeListener(_onSelection);
    _projects.removeListener(_onSelection);
    _data.chatHandle.removeListener(_onChatHandle);
    _savedFiles.removeListener(refresh);
    _commit.removeListener(_onCommit);
    drafts.dispose();
  }
}
