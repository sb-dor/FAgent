import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';
import 'package:material_ui/material_ui.dart';

/// {@template pull_request_card}
/// The pull request of the branch: its title, how its checks go, and the failed ones with a button
/// that hands them to the agent. The other checks are there after a click.
/// {@endtemplate}
class PullRequestCard extends StatefulWidget {
  /// {@macro pull_request_card}
  const PullRequestCard({
    required this.status,
    required this.onOpen,
    required this.onFix,
    this.preparing,
    this.onArchive,
    super.key,
  });

  /// The pull request.
  final PullRequestStatus status;

  /// Opens the page of the pull request or of a check.
  final ValueChanged<Uri> onOpen;

  /// Hands a failed check to the agent; `null` without a chat.
  final ValueChanged<PullRequestCheck>? onFix;

  /// The check whose log is being read.
  final PullRequestCheck? preparing;

  /// Puts the chat of the pull request away once that is merged; `null` where there is no such chat.
  final VoidCallback? onArchive;

  @override
  State<PullRequestCard> createState() => _PullRequestCardState();
}

class _PullRequestCardState extends State<PullRequestCard> {
  bool _showsAll = false;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final small = Theme.of(context).textTheme.bodySmall;
    final status = widget.status;
    final isOpen = status.state == PullRequestState.open;
    final checks = isOpen ? status.checks : const <PullRequestCheck>[];
    final (label, color) = switch (status.state) {
      PullRequestState.merged => (localization.pullRequestMerged, colors.accent),
      PullRequestState.closed => (localization.pullRequestClosed, colors.danger),
      PullRequestState.open => (
        status.isDraft ? localization.pullRequestDraft : null,
        colors.muted,
      ),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
      decoration: BoxDecoration(
        color: colors.bg,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(AppRadius.medium),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.call_merge, size: 14, color: isOpen ? colors.ok : color),
              const SizedBox(width: 6),
              Expanded(
                child: _Link(
                  text: '#${status.number} ${status.title}',
                  style: small?.copyWith(color: colors.text, fontWeight: FontWeight.w500),
                  onTap: () => widget.onOpen(status.url),
                ),
              ),
              if (label != null) ...<Widget>[
                const SizedBox(width: 8),
                Text(label, style: small?.copyWith(color: color)),
              ],
              if (checks.isEmpty)
                const SizedBox(width: 4, height: 28)
              else ...<Widget>[
                const SizedBox(width: 8),
                _Counts(status: status),
                IconButton(
                  tooltip: localization.checksAll,
                  iconSize: 16,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                  onPressed: () => setState(() => _showsAll = !_showsAll),
                  icon: Icon(_showsAll ? Icons.expand_less : Icons.expand_more),
                ),
              ],
            ],
          ),
          if (isOpen && status.hasConflicts)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                localization.pullRequestConflicts(status.base),
                style: small?.copyWith(color: colors.warn),
              ),
            ),
          if (status.state == PullRequestState.merged)
            if (widget.onArchive case final onArchive?)
              Padding(
                padding: const EdgeInsets.only(bottom: 4, right: 4),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: CompactButton(
                    label: localization.pullRequestArchiveChat,
                    onPressed: onArchive,
                  ),
                ),
              ),
          for (final check in checks)
            if (_showsAll || check.state == CheckState.failed) _row(check),
        ],
      ),
    );
  }

  Widget _row(PullRequestCheck check) {
    final localization = Localization.of(context);
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.text);
    final url = check.url;
    final onFix = widget.onFix;
    final isPreparing = check == widget.preparing;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4, right: 4),
      child: Row(
        children: <Widget>[
          _CheckIcon(check.state),
          const SizedBox(width: 6),
          Expanded(
            child: url == null
                ? Text(check.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: small)
                : _Link(text: check.name, style: small, onTap: () => widget.onOpen(url)),
          ),
          if (check.state == CheckState.failed && onFix != null) ...<Widget>[
            const SizedBox(width: 8),
            Flexible(
              child: Tooltip(
                message: localization.checkFixHint,
                child: CompactButton(
                  label: isPreparing ? localization.checkReadingLog : localization.checkFix,
                  onPressed: widget.preparing == null ? () => onFix(check) : null,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// How many checks went which way.
class _Counts extends StatelessWidget {
  const _Counts({required this.status});

  final PullRequestStatus status;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.muted);
    final counts = <(CheckState, int)>[
      for (final state in CheckState.values)
        if (status.count(state) case final count when count > 0) (state, count),
    ];
    return Tooltip(
      message: <String>[
        for (final (state, count) in counts)
          switch (state) {
            CheckState.failed => localization.checksFailed(count),
            CheckState.running => localization.checksRunning(count),
            CheckState.passed => localization.checksPassed(count),
            CheckState.skipped => localization.checksSkipped(count),
          },
      ].join(', '),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: <Widget>[
          for (final (state, count) in counts)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: <Widget>[
                _CheckIcon(state),
                Text('$count', style: small),
              ],
            ),
        ],
      ),
    );
  }
}

class _CheckIcon extends StatelessWidget {
  const _CheckIcon(this.state);

  final CheckState state;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (icon, color) = switch (state) {
      CheckState.failed => (Icons.cancel, colors.danger),
      CheckState.running => (Icons.schedule, colors.warn),
      CheckState.passed => (Icons.check_circle, colors.ok),
      CheckState.skipped => (Icons.remove_circle_outline, colors.muted),
    };
    return Icon(icon, size: 13, color: color);
  }
}

/// Text that opens a page.
class _Link extends StatelessWidget {
  const _Link({required this.text, required this.style, required this.onTap});

  final String text;
  final TextStyle? style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.small),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
    ),
  );
}
