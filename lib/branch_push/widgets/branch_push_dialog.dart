import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/git_error.dart';
import 'package:flutter_code_agent/branch_push/controller/branch_push_controller.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/widgets/commit_subjects.dart';
import 'package:flutter_code_agent/git_changes/widgets/git_place_row.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:material_ui/material_ui.dart';

/// {@template branch_push_dialog}
/// Shows which branch goes where and with which commits, and pushes it.
/// {@endtemplate}
class BranchPushDialog extends StatefulWidget {
  /// {@macro branch_push_dialog}
  const BranchPushDialog({required this.changes, super.key});

  /// Shows the dialog for [changes], which `canPush`. Completes with `true` once the branch is
  /// pushed.
  static Future<bool> show(BuildContext context, GitChanges changes) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => BranchPushDialog(changes: changes),
      ) ??
      false;

  /// The repository.
  final GitChanges changes;

  @override
  State<BranchPushDialog> createState() => _BranchPushDialogState();
}

class _BranchPushDialogState extends State<BranchPushDialog> {
  late final BranchPushController _controller;

  @override
  void initState() {
    super.initState();
    _controller = BranchPushController(repository: Dependencies.of(context).branchPushRepository);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final small = Theme.of(context).textTheme.bodySmall;
    final GitChanges(:root, :isPublished, :isOnMain) = widget.changes;
    final branch = widget.changes.branch!;
    final remote = widget.changes.remote!;
    return StateConsumer<BranchPushController, BranchPushState>(
      controller: _controller,
      listener: (context, controller, previous, current) {
        if (current is BranchPush$CompletedState) Navigator.pop(context, true);
      },
      builder: (context, state, _) {
        final isRunning = state is BranchPush$InProgressState;
        return PopScope(
          canPop: !isRunning,
          child: AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
            title: Text(localization.pushTitle(remote.name)),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    GitPlaceRow(label: localization.pushBranch, value: branch),
                    GitPlaceRow(label: localization.pushTo, value: remote.address),
                    if (isOnMain || !isPublished)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          isOnMain ? localization.pushMainBranch : localization.pushNewBranch,
                          style: small?.copyWith(color: isOnMain ? colors.warn : colors.muted),
                        ),
                      ),
                    const SizedBox(height: 12),
                    CommitSubjects(
                      subjects: widget.changes.unpushed,
                      count: widget.changes.unpushedCount,
                    ),
                    if (state case BranchPush$ErrorState(:final error))
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: GitError(title: localization.pushFailed, error: error),
                      ),
                    if (isRunning)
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
                onPressed: isRunning ? _controller.cancel : () => Navigator.pop(context, false),
                child: Text(localization.cancel),
              ),
              FilledButton(
                onPressed: isRunning
                    ? null
                    : () => _controller.push(
                        root,
                        remote: remote.name,
                        branch: branch,
                        head: widget.changes.head!,
                      ),
                child: Text(localization.pushAction),
              ),
            ],
          ),
        );
      },
    );
  }
}
