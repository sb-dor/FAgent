import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/git_error.dart';
import 'package:flutter_code_agent/_core/widget/outlined_input.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/widgets/commit_subjects.dart';
import 'package:flutter_code_agent/git_changes/widgets/git_place_row.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/pull_request/controller/pull_request_controller.dart';
import 'package:flutter_code_agent/pull_request/controller/pull_request_draft_controller.dart';
import 'package:flutter_code_agent/pull_request/widgets/controllers/pull_request_form.dart';
import 'package:l/l.dart';
import 'package:material_ui/material_ui.dart';

/// {@template pull_request_dialog}
/// Shows which branch goes where and with which commits, asks for the words, then pushes the
/// branch and creates the pull request. Its page opens in the browser.
/// {@endtemplate}
class PullRequestDialog extends StatefulWidget {
  /// {@macro pull_request_dialog}
  const PullRequestDialog({required this.changes, super.key});

  /// Shows the dialog for [changes], which `canPropose`. Completes when it closes; the branch may
  /// be another one then, even if there is no pull request.
  static Future<void> show(BuildContext context, GitChanges changes) => showDialog<void>(
    context: context,
    builder: (context) => PullRequestDialog(changes: changes),
  );

  /// The repository.
  final GitChanges changes;

  @override
  State<PullRequestDialog> createState() => _PullRequestDialogState();
}

class _PullRequestDialogState extends State<PullRequestDialog> {
  late final PullRequestDraftController _draftController;
  late final PullRequestController _controller;
  late final PullRequestForm _form = PullRequestForm(changes: widget.changes);

  @override
  void initState() {
    super.initState();
    final repository = Dependencies.of(context).pullRequestRepository;
    _controller = PullRequestController(repository: repository);
    _draftController = PullRequestDraftController(repository: repository)..load(widget.changes);
  }

  @override
  void dispose() {
    _draftController.dispose();
    _controller.dispose();
    _form.dispose();
    super.dispose();
  }

  void _create({required bool withCli}) => _controller.open(
    widget.changes,
    base: _form.base.text.trim(),
    title: _form.title.text.trim(),
    body: _form.body.text.trim(),
    withCli: withCli,
    newBranch: _form.newBranch,
  );

  /// Opens [page] and closes the dialog, or leaves the address on it when there is no browser.
  Future<void> _openPage(Uri page) async {
    try {
      await Dependencies.of(context).openUrl(page);
      if (mounted) Navigator.pop(context);
    } on Object catch (error, stackTrace) {
      l.w('Could not open the page of the pull request: $error', stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) =>
      StateConsumer<PullRequestDraftController, PullRequestDraftState>(
        controller: _draftController,
        listener: (context, controller, previous, current) {
          if (current case PullRequestDraft$CompletedState(:final draft)) _form.fill(draft);
        },
        builder: (context, draftState, _) => StateConsumer<PullRequestController, PullRequestState>(
          controller: _controller,
          listener: (context, controller, previous, current) {
            if (current case PullRequest$CompletedState(:final page)) _openPage(page).ignore();
          },
          builder: (context, state, _) => ListenableBuilder(
            listenable: _form,
            builder: (context, _) => _dialog(context, draftState, state),
          ),
        ),
      );

  Widget _dialog(BuildContext context, PullRequestDraftState draftState, PullRequestState state) {
    final localization = Localization.of(context);
    final isRunning = state is PullRequest$InProgressState;
    final hasCli = switch (draftState) {
      PullRequestDraft$CompletedState(:final draft) => draft.hasCli,
      _ => false,
    };
    final canCreate =
        draftState is PullRequestDraft$CompletedState &&
        !isRunning &&
        state is! PullRequest$CompletedState &&
        _form.isComplete(withTitle: hasCli);
    return PopScope(
      canPop: !isRunning,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
        title: Text(localization.pullRequestTitle),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ...switch (draftState) {
                  PullRequestDraft$InProgressState() => const <Widget>[LinearProgressIndicator()],
                  PullRequestDraft$ErrorState(:final error) => <Widget>[
                    GitError(title: localization.pullRequestNotPrepared, error: error),
                  ],
                  PullRequestDraft$CompletedState(:final draft) => <Widget>[
                    _PullRequestFields(
                      form: _form,
                      subjects: draft.subjects,
                      hasCli: draft.hasCli,
                      enabled: !isRunning,
                    ),
                  ],
                },
                if (isRunning)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: LinearProgressIndicator(),
                  ),
                if (state case PullRequest$ErrorState(:final error))
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: GitError(title: localization.pullRequestFailed, error: error),
                  ),
                if (state case PullRequest$CompletedState(:final page))
                  Padding(padding: const EdgeInsets.only(top: 12), child: SelectableText('$page')),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: isRunning ? _controller.cancel : () => Navigator.pop(context),
            child: Text(localization.cancel),
          ),
          if (hasCli && state is PullRequest$ErrorState)
            TextButton(
              onPressed: canCreate ? () => _create(withCli: false) : null,
              child: Text(localization.pullRequestOpenPage),
            ),
          FilledButton(
            onPressed: canCreate ? () => _create(withCli: hasCli) : null,
            child: Text(
              hasCli ? localization.pullRequestCreate : localization.pullRequestPushAndOpen,
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the commits go, and the fields of the pull request.
class _PullRequestFields extends StatelessWidget {
  const _PullRequestFields({
    required this.form,
    required this.subjects,
    required this.hasCli,
    required this.enabled,
  });

  final PullRequestForm form;
  final List<String> subjects;
  final bool hasCli;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.muted);
    final changes = form.changes;
    final remote = changes.remote!;
    final target = changes.target!;
    Widget field(TextEditingController controller, String label, {int lines = 1, String? error}) =>
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextField(
            controller: controller,
            enabled: enabled,
            minLines: lines,
            maxLines: lines == 1 ? 1 : lines * 2,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.colors.text),
            cursorColor: context.colors.accent,
            decoration: outlinedInput(context, label: label, error: error),
          ),
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (!form.needsBranch) GitPlaceRow(label: localization.pushBranch, value: changes.branch!),
        GitPlaceRow(label: localization.pushTo, value: remote.address),
        if (target.address != remote.address)
          GitPlaceRow(label: localization.pullRequestInto, value: target.address),
        if (form.needsBranch) ...<Widget>[
          field(
            form.branch,
            localization.pullRequestNewBranch,
            error: form.isSameBranch ? localization.pullRequestSameBranch : null,
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(localization.pullRequestNewBranchHint, style: muted),
          ),
        ],
        field(form.base, localization.pullRequestBase),
        // Without `gh` these are written on the page of the site.
        if (hasCli) ...<Widget>[
          field(form.title, localization.pullRequestName),
          field(form.body, localization.pullRequestBody, lines: 4),
        ],
        const SizedBox(height: 12),
        CommitSubjects(subjects: subjects, count: changes.proposedCount),
        if (!hasCli)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(localization.pullRequestPageHint, style: muted),
          ),
      ],
    );
  }
}
