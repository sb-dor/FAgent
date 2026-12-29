import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/git_error.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/project_copy_deletion/controller/project_copy_deletion_controller.dart';
import 'package:flutter_code_agent/project_copy_deletion/models/copy_contents.dart';
import 'package:material_ui/material_ui.dart';

/// {@template copy_deletion_dialog}
/// Asks before a copy, or all copies of a project, are deleted: names what is lost and what stays.
/// {@endtemplate}
class CopyDeletionDialog extends StatefulWidget {
  /// {@macro copy_deletion_dialog}
  const CopyDeletionDialog({
    required this.projectId,
    required this.question,
    required this.action,
    required this.isProject,
    super.key,
  });

  /// Shows the dialog. Completes with `true` once the copies are deleted.
  static Future<bool> show(
    BuildContext context, {
    required int projectId,
    required String question,
    required String action,
    bool isProject = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => CopyDeletionDialog(
          projectId: projectId,
          question: question,
          action: action,
          isProject: isProject,
        ),
      ) ??
      false;

  /// `projects.id` of the copy, or of the project whose copies go.
  final int projectId;

  /// What the user asked for: to delete the chat, or to remove the project.
  final String question;

  /// The button that does it when no work is lost.
  final String action;

  /// The copies of a project go: their number is told.
  final bool isProject;

  @override
  State<CopyDeletionDialog> createState() => _CopyDeletionDialogState();
}

class _CopyDeletionDialogState extends State<CopyDeletionDialog> {
  late final ProjectCopyDeletionController _controller;

  @override
  void initState() {
    super.initState();
    _controller = ProjectCopyDeletionController(
      repository: Dependencies.of(context).projectCopyDeletionRepository,
      projectId: widget.projectId,
    )..look();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// What the user should know about [copy].
  List<String> _notes(CopyContents copy) {
    final localization = Localization.of(context);
    final branch = copy.branch ?? localization.gitDetachedHead;
    return <String>[
      if (copy.isUnreadable) localization.copyDeleteUnreadable(branch),
      if (copy.uncommitted > 0) localization.copyDeleteUncommitted(copy.uncommitted, branch),
      if (copy.localFiles > 0) localization.copyDeleteLocalFiles(copy.localFiles, branch),
      if (copy.submoduleCommits > 0)
        localization.copyDeleteSubmodules(copy.submoduleCommits, branch),
      if (copy.ownCommits > 0)
        if (copy.branch == null)
          localization.copyDeleteDetached(copy.ownCommits)
        else
          localization.copyDeleteCommits(copy.ownCommits, branch),
    ];
  }

  @override
  Widget build(BuildContext context) =>
      StateConsumer<ProjectCopyDeletionController, ProjectCopyDeletionState>(
        controller: _controller,
        listener: (context, controller, previous, current) {
          if (current is ProjectCopyDeletion$CompletedState) Navigator.pop(context, true);
        },
        builder: (context, state, _) {
          final localization = Localization.of(context);
          final colors = context.colors;
          final small = Theme.of(context).textTheme.bodySmall;
          final isRunning = state is ProjectCopyDeletion$InProgressState;
          final copies = switch (state) {
            ProjectCopyDeletion$SeenState(:final copies) ||
            ProjectCopyDeletion$InProgressState(:final copies) => copies,
            _ => null,
          };
          final losesWork = copies?.values.any((copy) => copy.losesWork) ?? false;
          return PopScope(
            canPop: !isRunning,
            child: AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: <Widget>[
                      Text(widget.question),
                      if (copies != null && widget.isProject)
                        Text(localization.copyDeleteCopies(copies.length)),
                      for (final copy in copies?.values ?? const <CopyContents>[])
                        for (final note in _notes(copy))
                          Text(
                            note,
                            style: small?.copyWith(
                              color: copy.losesWork ? colors.warn : colors.muted,
                            ),
                          ),
                      if (state case ProjectCopyDeletion$SeenState(hasChanged: true))
                        Text(
                          localization.copyDeleteChanged,
                          style: small?.copyWith(color: colors.warn),
                        ),
                      if (state
                          case ProjectCopyDeletion$SeenState(:final error?) ||
                              ProjectCopyDeletion$ErrorState(:final error?))
                        GitError(title: localization.copyDeleteFailed, error: error),
                      if (isRunning || state is ProjectCopyDeletion$InitialState)
                        const LinearProgressIndicator(),
                    ],
                  ),
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: isRunning ? null : () => Navigator.pop(context, false),
                  child: Text(localization.cancel),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: colors.danger),
                  onPressed: state is ProjectCopyDeletion$SeenState ? _controller.delete : null,
                  child: Text(losesWork ? localization.copyDeleteWithChanges : widget.action),
                ),
              ],
            ),
          );
        },
      );
}
