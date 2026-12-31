import 'dart:math' as math;

import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/chat/widgets/usage_text.dart';
import 'package:flutter_code_agent/usage_stats/models/usage_stats.dart';
import 'package:material_ui/material_ui.dart';

/// {@template usage_chart}
/// A bar for each of [days], the oldest on the left.
/// {@endtemplate}
class UsageChart extends StatelessWidget {
  /// {@macro usage_chart}
  const UsageChart({required this.days, super.key});

  /// Height of the bars at the top of the scale.
  static const double _height = 140;

  /// Every day of the period.
  final List<DayUsage> days;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final format = UsageText.of(context);
    final material = MaterialLocalizations.of(context);
    final small = Theme.of(context).textTheme.labelSmall!.copyWith(color: colors.muted);
    final top = scaleTop(days.map((day) => day.usage?.total ?? 0).reduce((a, b) => a > b ? a : b));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(format.tokens(top), style: small),
        const SizedBox(height: 4),
        SizedBox(
          height: _height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.symmetric(horizontal: BorderSide(color: colors.border)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final day in days)
                  Expanded(
                    child: UsageBar(day: day, top: top),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(material.formatShortMonthDay(days.first.date), style: small),
            Text(material.formatShortMonthDay(days.last.date), style: small),
          ],
        ),
      ],
    );
  }
}

/// {@template usage_bar}
/// The bar of one [day] on a scale up to [top]; its numbers show on hover, over the whole height.
/// {@endtemplate}
class UsageBar extends StatelessWidget {
  /// {@macro usage_bar}
  const UsageBar({required this.day, required this.top, super.key});

  /// The day.
  final DayUsage day;

  /// The number at the top of the scale.
  final int top;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final format = UsageText.of(context);
    final date = MaterialLocalizations.of(context).formatMediumDate(day.date);
    final usage = day.usage;
    return Tooltip(
      message: usage == null
          ? '$date\n${localization.usageStatsNoTurns}'
          : '$date\n${localization.usageStatsTokens(format.tokens(usage.total))}\n'
                '${localization.usageStatsFromCache(format.tokens(usage.cachedRead))}\n'
                '${localization.usageStatsTurns(day.turns)}',
      waitDuration: Duration.zero,
      child: usage == null
          ? const SizedBox.expand()
          : LayoutBuilder(
              builder: (context, constraints) => Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  // A day with a turn always shows.
                  height: math.max(2, usage.total / top * constraints.maxHeight),
                  constraints: const BoxConstraints(maxWidth: 24),
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(
                    color: context.colors.accent,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                ),
              ),
            ),
    );
  }
}
