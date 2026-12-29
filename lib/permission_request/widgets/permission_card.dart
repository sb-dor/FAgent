import 'package:flutter_code_agent/_core/acp/app_tool_permission.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/diff_view.dart';
import 'package:flutter_code_agent/chat/models/app_action.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/diff_lines_cache.dart';
import 'package:material_ui/material_ui.dart';

/// {@template permission_card}
/// The agent asks before acting: what it wants to do (command or diff) and the
/// options it offers. The title tells the request type; once answered, the
/// card shows the decision.
///
/// Buttons: the primary allow (Enter), "always", the primary reject (Escape), the
/// other options, and "reject and say…" when [onRejectAndSay] is set. The Enter and Esc hints show
/// on the [keyboardTarget] card only.
/// {@endtemplate}
class PermissionCard extends StatelessWidget {
  /// {@macro permission_card}
  const PermissionCard({
    required this.item,
    required this.onAnswer,
    this.onRejectAndSay,
    this.keyboardTarget = false,
    super.key,
  });

  /// The request.
  final PermissionItem item;

  /// Called with the chosen `optionId`.
  final ValueChanged<String> onAnswer;

  /// Declines the request and lets the user say what to do instead; `null` hides the button (it
  /// is also hidden when the agent offers no `reject_once` option).
  final VoidCallback? onRejectAndSay;

  /// Enter and Esc answer this card (it is the latest waiting request): only then do the buttons
  /// show the key hints.
  final bool keyboardTarget;

  /// What the agent wants to do in the running app.
  static String _actionTitle(GeneratedLocalization localization, AppAction action) =>
      switch (action) {
        AppAction(tool: 'enter_text', :final target?, text: '') => localization.permissionAppClear(
          target,
        ),
        AppAction(tool: 'enter_text', :final target?) => localization.permissionAppType(target),
        AppAction(tool: 'enter_text') => localization.permissionAppTypeUnknown,
        AppAction(tool: 'scroll', :final until?) => localization.permissionAppScrollTo(until),
        AppAction(tool: 'scroll') => localization.permissionAppScroll,
        AppAction(:final point?) => localization.permissionAppTapPoint(point),
        AppAction(:final target?) => localization.permissionAppTap(target),
        _ => localization.permissionAppTapUnknown,
      };

  /// The name of [option]: the agent's word, but the app's own option is in the user's language.
  static String _optionName(GeneratedLocalization localization, PermissionOptionView option) =>
      option.optionId == allowInChatOption ? localization.permissionAlwaysInChat : option.name;

  String _title(GeneratedLocalization localization) => item.action != null
      ? _actionTitle(localization, item.action!)
      : item.command != null
      ? localization.permissionRunCommand
      : item.diffs.isNotEmpty
      ? localization.permissionApplyEdits
      : item.title;

  /// Options in button order: primary allow, "always", primary reject, the rest.
  List<PermissionOptionView> get _ordered {
    final accept = item.acceptOption;
    final reject = item.rejectOption;
    int rank(PermissionOptionView o) => o == accept
        ? 0
        : o.kind == 'allow_always'
        ? 1
        : o == reject
        ? 2
        : 3;
    return item.options.toList()..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  Widget _button(GeneratedLocalization localization, PermissionOptionView option) {
    final name = _optionName(localization, option);
    final label = keyboardTarget && option == item.acceptOption
        ? _WithHint(name, '↵', opacity: 0.7)
        : keyboardTarget && option == item.rejectOption
        ? _WithHint(name, 'Esc', opacity: 0.6)
        : Text(name);
    void onPressed() => onAnswer(option.optionId);
    return option == item.acceptOption
        ? FilledButton(onPressed: onPressed, child: label)
        : option == item.rejectOption || option.kind == 'allow_always'
        ? OutlinedButton(onPressed: onPressed, child: label)
        : TextButton(onPressed: onPressed, child: label);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    final localization = Localization.of(context);
    final pending = item.state == PermissionState.pending;
    final action = item.action;
    final typed = action?.text ?? '';
    final block = typed.isNotEmpty ? typed : item.command;
    final muted = theme.textTheme.bodySmall?.copyWith(color: colors.muted);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: pending ? colors.warnSoft : colors.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: pending ? colors.warn : colors.border),
        borderRadius: BorderRadius.circular(AppRadius.medium),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.pan_tool_outlined, size: 18, color: colors.warn),
                const SizedBox(width: 8),
                Expanded(child: Text(_title(localization), style: theme.textTheme.labelLarge)),
              ],
            ),
            if (block != null) ...<Widget>[
              const SizedBox(height: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadius.small),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: SelectableText(
                    typed.isNotEmpty ? block : '\$ $block',
                    style: AppText.mono(context, size: 13),
                  ),
                ),
              ),
            ],
            if (action != null && action.point != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(switch (action.target) {
                final target? => localization.permissionAppPointKnown(target),
                null => localization.permissionAppPointUnknown,
              }, style: muted),
            ],
            if (action?.submit ?? false) ...<Widget>[
              const SizedBox(height: 8),
              Text(localization.permissionAppSubmit, style: muted),
            ],
            if (pending) _PermissionDiffs(diffs: item.diffs),
            const SizedBox(height: 12),
            if (pending) ...<Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final option in _ordered) _button(localization, option),
                  if (onRejectAndSay != null && item.rejectOption != null)
                    TextButton(
                      onPressed: onRejectAndSay,
                      style: TextButton.styleFrom(foregroundColor: colors.muted),
                      child: Text(localization.permissionRejectAndSay),
                    ),
                ],
              ),
              if (item.options.any((option) => option.optionId == allowInChatOption)) ...<Widget>[
                const SizedBox(height: 8),
                Text(localization.permissionAlwaysInChatHint, style: muted),
              ],
            ] else
              Text(_outcome(localization), style: muted),
          ],
        ),
      ),
    );
  }

  String _outcome(GeneratedLocalization localization) {
    switch (item.state) {
      case PermissionState.selected:
        final option = item.options.where((o) => o.optionId == item.selectedOptionId).firstOrNull;
        final verdict = (option?.allows ?? false)
            ? localization.permissionAllowed
            : localization.permissionRejected;
        return option == null ? verdict : '$verdict · ${_optionName(localization, option)}';
      case PermissionState.cancelled:
        return localization.permissionCancelled;
      case PermissionState.stale:
        return localization.permissionStale;
      case PermissionState.pending:
        return '';
    }
  }
}

/// Button label with the key that answers from the keyboard, as a faded suffix.
class _WithHint extends StatelessWidget {
  const _WithHint(this.label, this.hint, {required this.opacity});

  final String label;
  final String hint;
  final double opacity;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Flexible(child: Text(label)),
      const SizedBox(width: 8),
      Opacity(
        opacity: opacity,
        child: Text(hint, style: const TextStyle(fontSize: 12)),
      ),
    ],
  );
}

/// The diffs of a pending request; owns the cache that computes them off the UI isolate.
class _PermissionDiffs extends StatefulWidget {
  const _PermissionDiffs({required this.diffs});

  final List<ToolDiffContent> diffs;

  @override
  State<_PermissionDiffs> createState() => _PermissionDiffsState();
}

class _PermissionDiffsState extends State<_PermissionDiffs> {
  late final DiffLinesCache _diffLines = DiffLinesCache(
    onReady: () {
      if (mounted) setState(() {});
    },
  );

  @override
  void dispose() {
    _diffLines.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final diffs = widget.diffs;
    final lines = _diffLines.resolve(diffs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var i = 0; i < diffs.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: DiffView(
              path: diffs[i].path,
              oldText: diffs[i].oldText,
              newText: diffs[i].newText,
              lines: lines[i],
            ),
          ),
      ],
    );
  }
}
