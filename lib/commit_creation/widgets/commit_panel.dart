import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/_core/widget/git_error.dart';
import 'package:flutter_code_agent/commit_creation/controller/commit_controller.dart';
import 'package:flutter_code_agent/commit_creation/widgets/controllers/commit_draft.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:material_ui/material_ui.dart';

/// {@template commit_panel}
/// The message of a commit and its buttons, under the list of files.
/// {@endtemplate}
class CommitPanel extends StatelessWidget {
  /// {@macro commit_panel}
  const CommitPanel({
    required this.draft,
    required this.files,
    required this.state,
    required this.onCommit,
    required this.onCancel,
    required this.onAskAgent,
    super.key,
  });

  /// The message.
  final CommitDraft draft;

  /// The selected files.
  final List<GitFile> files;

  /// The commit of this repository that runs or ended last.
  final CommitState state;

  /// Commits [files].
  final VoidCallback onCommit;

  /// Stops the running commit.
  final VoidCallback onCancel;

  /// Lets the agent commit [files]; `null` without a chat.
  final VoidCallback? onAskAgent;

  bool get _isRunning => state is Commit$InProgressState;

  bool get _canCommit => !_isRunning && files.isNotEmpty && draft.message.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) {
      final localization = Localization.of(context);
      final colors = context.colors;
      final small = Theme.of(context).textTheme.bodySmall;
      final secrets = <String>[
        for (final file in files)
          if (file.isSecret) file.path,
      ];
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          CallbackShortcuts(
            bindings: <ShortcutActivator, VoidCallback>{
              const SingleActivator(LogicalKeyboardKey.enter, meta: true): _commitIfPossible,
              const SingleActivator(LogicalKeyboardKey.enter, control: true): _commitIfPossible,
            },
            child: TextField(
              controller: draft.message,
              readOnly: _isRunning,
              minLines: 1,
              maxLines: 5,
              style: small,
              decoration: InputDecoration(
                hintText: localization.commitMessageHint,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
            ),
          ),
          if (secrets.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                localization.commitSecretWarning(secrets.join(', ')),
                style: small?.copyWith(color: colors.warn),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              CompactButton(
                primary: true,
                label: _isRunning
                    ? localization.commitRunning
                    : localization.commitAction(files.length),
                onPressed: _canCommit ? onCommit : null,
              ),
              if (_isRunning)
                CompactButton(label: localization.cancel, onPressed: onCancel)
              else if (onAskAgent case final ask?)
                Tooltip(
                  message: localization.commitAskAgentHint,
                  child: CompactButton(
                    label: localization.commitAskAgent,
                    onPressed: files.isEmpty ? null : ask,
                  ),
                ),
              if (state case Commit$CompletedState(:final hash))
                Text(localization.commitDone(hash), style: small?.copyWith(color: colors.ok)),
            ],
          ),
          if (state case Commit$ErrorState(:final error))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: GitError(title: localization.commitFailed, error: error),
            ),
        ],
      );
    },
  );

  void _commitIfPossible() {
    if (_canCommit) onCommit();
  }
}
