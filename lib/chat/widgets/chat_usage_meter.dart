import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/chat/models/chat_usage.dart';
import 'package:flutter_code_agent/chat/widgets/usage_details.dart';
import 'package:flutter_code_agent/chat/widgets/usage_text.dart';
import 'package:material_ui/material_ui.dart';

/// {@template chat_usage_meter}
/// How full the chat's context is: a ring and the share (`5%`), or the chat's tokens when the
/// agent reports no context window. Hovering shows [UsageDetails]. Nothing when the agent
/// reported no usage.
/// {@endtemplate}
class ChatUsageMeter extends StatelessWidget {
  /// {@macro chat_usage_meter}
  const ChatUsageMeter({required this.usage, super.key});

  /// The chat's usage.
  final ChatUsage usage;

  @override
  Widget build(BuildContext context) {
    if (usage.isEmpty) return const SizedBox.shrink();
    final localization = Localization.of(context);
    final format = UsageText.of(context);
    final colors = context.colors;
    final fraction = usage.contextFraction;
    final color = usageColor(context, fraction);
    final label = switch (fraction) {
      final value? when value > 0 && value < 0.01 => '<${format.percent(0.01)}',
      final value? => format.percent(value),
      null => format.tokens(usage.tokens?.total ?? 0),
    };
    return UsageTooltip(
      above: true,
      details: UsageDetails(
        usage: usage,
        tokens: usage.tokens,
        tokensTitle: localization.usageThisChat,
      ),
      child: Semantics(
        label: fraction == null
            ? null
            : localization.usageContextOf(
                format.tokens(usage.contextUsed!),
                format.tokens(usage.contextSize!),
              ),
        // The label says what the ring and the share show.
        excludeSemantics: fraction != null,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (fraction != null) ...<Widget>[
                SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(
                    value: fraction.clamp(0, 1).toDouble(),
                    strokeWidth: 2,
                    strokeCap: StrokeCap.round,
                    color: color,
                    backgroundColor: colors.border,
                  ),
                ),
                const SizedBox(width: 6),
              ] else
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(Icons.data_usage_rounded, size: 14, color: colors.muted),
                ),
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: fraction != null && fraction >= UsageDetails.warnFrom
                      ? color
                      : colors.muted,
                  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
