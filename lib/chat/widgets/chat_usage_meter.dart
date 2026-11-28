import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/chat/models/chat_usage.dart';
import 'package:flutter_code_agent/chat/widgets/usage_text.dart';
import 'package:material_ui/material_ui.dart';

/// {@template chat_usage_meter}
/// How full the chat's context is (a ring and `39K / 1M`), with the tokens of its turns and its
/// cost in the tooltip. Nothing when the agent reported no usage.
/// {@endtemplate}
class ChatUsageMeter extends StatelessWidget {
  /// {@macro chat_usage_meter}
  const ChatUsageMeter({required this.usage, super.key});

  /// The chat's usage.
  final ChatUsage usage;

  /// From this share of the context window the meter warns.
  static const double warnFrom = 0.8;

  /// From this share of the context window the meter shows danger.
  static const double dangerFrom = 0.95;

  @override
  Widget build(BuildContext context) {
    if (usage.isEmpty) return const SizedBox.shrink();
    final localization = Localization.of(context);
    final format = UsageText.of(context);
    final colors = context.colors;
    final fraction = usage.contextFraction;
    final tokens = usage.tokens;
    final cost = usage.cost;
    final color = switch (fraction) {
      final value? when value >= dangerFrom => colors.danger,
      final value? when value >= warnFrom => colors.warn,
      _ => colors.muted,
    };
    final lines = <String>[
      if (fraction != null)
        localization.usageContext(
          format.tokens(usage.contextUsed!),
          format.tokens(usage.contextSize!),
          format.percent(fraction),
        ),
      if (tokens != null) ...<String>[
        localization.usageTokens(format.tokens(tokens.total)),
        localization.usageTokensBreakdown(
          format.tokens(tokens.input),
          format.tokens(tokens.cachedRead + tokens.cachedWrite),
          format.tokens(tokens.output),
        ),
        if (tokens.thought > 0) localization.usageThought(format.tokens(tokens.thought)),
      ],
      if (cost != null) localization.usageCost(format.cost(cost)),
      localization.usageSource,
    ];
    final label = fraction != null
        ? '${format.tokens(usage.contextUsed!)} / ${format.tokens(usage.contextSize!)}'
        : format.tokens(tokens?.total ?? 0);
    return Tooltip(
      message: lines.join('\n'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (fraction != null) ...<Widget>[
              SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  value: fraction.clamp(0, 1).toDouble(),
                  strokeWidth: 2.5,
                  color: color,
                  backgroundColor: colors.border,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color)),
          ],
        ),
      ),
    );
  }
}
