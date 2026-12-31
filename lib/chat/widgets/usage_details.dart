import 'package:flutter_code_agent/_core/acp/plan_limit.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/utils/moment_text.dart';
import 'package:flutter_code_agent/chat/models/chat_usage.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_code_agent/chat/widgets/usage_text.dart';
import 'package:material_ui/material_ui.dart';

/// The color of a context [fraction]: muted, then warn from [warnFrom], danger from [dangerFrom].
Color usageColor(BuildContext context, double? fraction) {
  final colors = context.colors;
  return switch (fraction) {
    final value? when value >= UsageDetails.dangerFrom => colors.danger,
    final value? when value >= UsageDetails.warnFrom => colors.warn,
    _ => colors.accent,
  };
}

/// {@template usage_tooltip}
/// Shows [details] in a card while [child] is hovered.
/// {@endtemplate}
class UsageTooltip extends StatelessWidget {
  /// {@macro usage_tooltip}
  const UsageTooltip({required this.details, required this.child, this.above = false, super.key});

  /// The card's content.
  final UsageDetails details;

  /// What shows the card when hovered.
  final Widget child;

  /// The card opens above [child] (in the composer, at the bottom of the window).
  final bool above;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Tooltip(
      richMessage: WidgetSpan(child: details),
      preferBelow: !above,
      verticalOffset: 18,
      waitDuration: const Duration(milliseconds: 250),
      padding: EdgeInsets.zero,
      decoration: BoxDecoration(
        // As the app's menus.
        color: colors.bg,
        borderRadius: BorderRadius.circular(AppRadius.medium),
        border: Border.all(color: colors.border),
        boxShadow: <BoxShadow>[
          BoxShadow(color: colors.shadow, blurRadius: 16, offset: const Offset(0, 4)),
        ],
      ),
      child: child,
    );
  }
}

/// {@template usage_details}
/// The context window, the tokens, the cost and the limits of the plan, as a small table.
///
/// [usage] gives all but the tokens; [tokens] under [tokensTitle] give the rows.
/// {@endtemplate}
class UsageDetails extends StatelessWidget {
  /// {@macro usage_details}
  const UsageDetails({required this.tokensTitle, this.usage, this.tokens, super.key});

  /// From this share of the context window the meter warns.
  static const double warnFrom = 0.8;

  /// From this share of the context window the meter shows danger.
  static const double dangerFrom = 0.95;

  /// Width of the card.
  static const double width = 264;

  /// The chat's context and cost; `null` for one turn.
  final ChatUsage? usage;

  /// The tokens to break down.
  final TurnUsage? tokens;

  /// The title over the [tokens] (`This chat`, `This turn`).
  final String tokensTitle;

  /// What people call the window of [limit]; `null` for one that would say nothing to them.
  static String? _limitName(GeneratedLocalization localization, PlanLimit limit) =>
      switch (limit.window) {
        'five_hour' => localization.usageLimitFiveHours,
        'seven_day' => localization.usageLimitWeek,
        'seven_day_opus' => localization.usageLimitWeekOf('Opus'),
        'seven_day_sonnet' => localization.usageLimitWeekOf('Sonnet'),
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final format = UsageText.of(context);
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final base = (textTheme.bodySmall ?? const TextStyle()).copyWith(
      fontSize: 12,
      height: 18 / 12,
      color: colors.muted,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    final strong = base.copyWith(color: colors.text, fontWeight: FontWeight.w600);
    final caption = base.copyWith(fontSize: 11, letterSpacing: 0.4, fontWeight: FontWeight.w600);
    final fraction = usage?.contextFraction;
    final tokens = this.tokens;
    final cost = usage?.cost;
    final now = DateTime.now();
    final limits = <(String, double, DateTime)>[
      for (final limit in usage?.limits ?? const <PlanLimit>[])
        if ((_limitName(localization, limit), limit.used) case (final name?, final used?)
            when limit.endsAt.isAfter(now))
          (name, used, limit.endsAt),
    ];

    Widget row(String label, String value, {bool bold = false, Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: bold ? strong : base)),
          Text(value, style: bold ? strong : base.copyWith(color: color ?? colors.text)),
        ],
      ),
    );

    Widget divider() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Divider(height: 1, thickness: 1, color: colors.border),
    );

    final sections = <List<Widget>>[
      if (fraction != null)
        <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: Text(localization.usageContextTitle, style: strong)),
              Text(
                format.percent(fraction),
                style: strong.copyWith(color: usageColor(context, fraction)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: fraction.clamp(0, 1).toDouble(),
              minHeight: 6,
              color: usageColor(context, fraction),
              backgroundColor: colors.border,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            localization.usageContextOf(
              format.tokens(usage!.contextUsed!),
              format.tokens(usage!.contextSize!),
            ),
            style: base,
          ),
        ],
      if (tokens != null)
        <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(tokensTitle.toUpperCase(), style: caption),
          ),
          row(localization.usageInput, format.tokens(tokens.input)),
          if (tokens.cachedRead > 0)
            row(localization.usageCacheRead, format.tokens(tokens.cachedRead)),
          if (tokens.cachedWrite > 0)
            row(localization.usageCacheWrite, format.tokens(tokens.cachedWrite)),
          row(localization.usageOutput, format.tokens(tokens.output)),
          if (tokens.thought > 0) row(localization.usageReasoning, format.tokens(tokens.thought)),
          const SizedBox(height: 4),
          row(localization.usageTotal, format.tokens(tokens.total), bold: true),
        ],
      if (cost != null) <Widget>[row(localization.usageCost, format.cost(cost), bold: true)],
      if (limits.isNotEmpty)
        <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(localization.usageLimits.toUpperCase(), style: caption),
          ),
          for (final (name, used, endsAt) in limits) ...<Widget>[
            row(
              name,
              format.percent(used),
              color: used < warnFrom ? null : usageColor(context, used),
            ),
            Text(
              localization.usageLimitResets(momentText(context, endsAt)),
              style: base.copyWith(fontSize: 11),
            ),
          ],
        ],
    ];
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final (index, section) in sections.indexed) ...<Widget>[
              if (index > 0) divider(),
              ...section,
            ],
            const SizedBox(height: 8),
            Text(localization.usageSource, style: base.copyWith(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
