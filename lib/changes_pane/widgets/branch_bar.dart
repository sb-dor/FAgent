import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:material_ui/material_ui.dart';

/// {@template branch_bar}
/// The branch and its remote, with the buttons that send the commits there.
/// {@endtemplate}
class BranchBar extends StatelessWidget {
  /// {@macro branch_bar}
  const BranchBar({
    required this.changes,
    required this.onRefresh,
    required this.onPush,
    required this.onPullRequest,
    this.isProposed = false,
    super.key,
  });

  /// The repository.
  final GitChanges changes;

  /// Reads the repository again.
  final VoidCallback onRefresh;

  /// Asks before the push; `null` while something else runs.
  final VoidCallback? onPush;

  /// Asks before the pull request; `null` while something else runs.
  final VoidCallback? onPullRequest;

  /// The branch has an open pull request already: a push is all it needs.
  final bool isProposed;

  @override
  Widget build(BuildContext context) {
    final canPropose = changes.canPropose && !isProposed;
    final localization = Localization.of(context);
    final colors = context.colors;
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.muted);
    final GitChanges(:branch, :remote) = changes;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.commit, size: 14, color: colors.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(
                      text: branch ?? localization.gitDetachedHead,
                      style: branch == null ? null : AppText.mono(context, size: 12),
                    ),
                    TextSpan(text: '  →  ${remote?.address ?? localization.gitNoRemote}'),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small,
              ),
            ),
            IconButton(
              tooltip: localization.changesRefresh,
              onPressed: onRefresh,
              iconSize: 14,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (remote != null && branch != null || canPropose)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                if (remote != null && branch != null)
                  Tooltip(
                    message: changes.canPush ? '' : localization.pushNothing,
                    child: CompactButton(
                      icon: Icons.arrow_upward,
                      label: changes.unpushedCount == 0
                          ? localization.pushAction
                          : '${localization.pushAction} · ${changes.unpushedCount}',
                      onPressed: changes.canPush ? onPush : null,
                    ),
                  ),
                if (canPropose)
                  CompactButton(
                    icon: Icons.call_merge,
                    label: localization.pullRequestAction,
                    onPressed: onPullRequest,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
