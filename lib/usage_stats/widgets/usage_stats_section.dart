import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/error_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/segmented_control.dart';
import 'package:flutter_code_agent/app_settings/widgets/settings_row.dart';
import 'package:flutter_code_agent/chat/widgets/usage_text.dart';
import 'package:flutter_code_agent/usage_stats/controller/usage_stats_controller.dart';
import 'package:flutter_code_agent/usage_stats/models/usage_stats.dart';
import 'package:flutter_code_agent/usage_stats/widgets/usage_chart.dart';
import 'package:flutter_code_agent/usage_stats/widgets/usage_stats_config_widget.dart';
import 'package:material_ui/material_ui.dart';

/// {@template usage_stats_section}
/// The "Usage" section of Settings: the tokens of the last days, by day and by project.
/// {@endtemplate}
class UsageStatsSection extends StatefulWidget {
  /// {@macro usage_stats_section}
  const UsageStatsSection({super.key});

  @override
  State<UsageStatsSection> createState() => _UsageStatsSectionState();
}

class _UsageStatsSectionState extends State<UsageStatsSection> {
  late final _scope = UsageStatsConfigInhWidget.of(context);
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final muted = Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.muted);
    return StateConsumer<UsageStatsController, UsageStatsState>(
      controller: _scope.controller,
      builder: (context, state, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SegmentedControl<int>(
            segments: <(int, String)>[
              for (final days in const <int>[7, 30, UsageStatsConfigWidget.longest])
                (days, localization.usageStatsDays(days)),
            ],
            selected: _days,
            onChanged: (days) => setState(() => _days = days),
          ),
          const SizedBox(height: 16),
          switch (state) {
            UsageStats$InitialState() ||
            UsageStats$InProgressState() => const Center(child: CircularProgressIndicator()),
            UsageStats$ErrorState(:final error) => SettingsCard(
              children: <Widget>[
                SettingsRow(
                  label: errorText(localization, error),
                  control: OutlinedButton(
                    onPressed: _scope.load,
                    child: Text(localization.agentsRetry),
                  ),
                ),
              ],
            ),
            UsageStats$CompletedState(:final turns) => _Stats(
              stats: UsageStats.of(turns, days: _days),
            ),
          },
          const SizedBox(height: 12),
          Text(localization.usageStatsHint, style: muted),
        ],
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.stats});

  final UsageStats stats;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final format = UsageText.of(context);
    final textTheme = Theme.of(context).textTheme;
    final colors = context.colors;
    final muted = textTheme.bodySmall!.copyWith(color: colors.muted);
    final total = stats.total;
    if (total == null) return Text(localization.usageStatsEmpty, style: muted);
    return SettingsCard(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(localization.usageStatsTitle, style: muted),
              Text(
                format.tokens(total.total),
                style: textTheme.headlineMedium!.copyWith(color: colors.text),
              ),
              Text(
                '${localization.usageStatsFromCache(format.tokens(total.cachedRead))} · '
                '${localization.usageStatsTurns(stats.turns)}',
                style: muted,
              ),
              const SizedBox(height: 20),
              UsageChart(days: stats.days),
            ],
          ),
        ),
        for (final project in stats.projects)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    project.name,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium!.copyWith(color: colors.text),
                  ),
                ),
                const SizedBox(width: 16),
                Text(
                  format.tokens(project.usage.total),
                  style: textTheme.bodyMedium!.copyWith(color: colors.text),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
