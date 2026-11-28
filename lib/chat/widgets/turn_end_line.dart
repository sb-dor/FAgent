import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_code_agent/chat/widgets/usage_details.dart';
import 'package:flutter_code_agent/chat/widgets/usage_text.dart';
import 'package:material_ui/material_ui.dart';

/// {@template turn_end_line}
/// The end of a turn: why it stopped, when that is worth saying, and the tokens it used
/// (`↑ 131K ↓ 2.67K`: input with the cache, output). Hovering the tokens shows [UsageDetails].
/// {@endtemplate}
class TurnEndLine extends StatelessWidget {
  /// {@macro turn_end_line}
  const TurnEndLine({required this.stopReason, this.usage, super.key});

  /// ACP `stopReason`.
  final String stopReason;

  /// The tokens of the turn.
  final TurnUsage? usage;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      fontSize: 12,
      color: colors.muted,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    final reason = switch (stopReason) {
      'end_turn' => null,
      'cancelled' => localization.turnCancelled,
      'refusal' => localization.turnRefused,
      _ => localization.turnLimit,
    };
    final usage = this.usage;
    Widget? tokens;
    if (usage != null) {
      final format = UsageText.of(context);
      Widget count(IconData icon, int value) => Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 12, color: colors.muted),
          const SizedBox(width: 2),
          Text(format.tokens(value), style: style),
        ],
      );
      tokens = UsageTooltip(
        details: UsageDetails(tokens: usage, tokensTitle: localization.usageThisTurn),
        child: Semantics(
          label:
              '${localization.usageInput} ${format.tokens(usage.input + usage.cachedRead + usage.cachedWrite)}, '
              '${localization.usageOutput} ${format.tokens(usage.output)}',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                count(
                  Icons.arrow_upward_rounded,
                  usage.input + usage.cachedRead + usage.cachedWrite,
                ),
                const SizedBox(width: 10),
                count(Icons.arrow_downward_rounded, usage.output),
              ],
            ),
          ),
        ),
      );
    }
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (reason != null) Text(reason, style: style),
          if (reason != null && tokens != null)
            Padding(
              // The tokens have their own padding.
              padding: const EdgeInsets.only(left: 6),
              child: Text('·', style: style),
            ),
          ?tokens,
        ],
      ),
    );
  }
}
