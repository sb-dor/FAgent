import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:material_ui/material_ui.dart';

/// {@template label_badge}
/// A small pill with one word in it, e.g. "Preview" or "Recommended".
/// {@endtemplate}
class LabelBadge extends StatelessWidget {
  /// {@macro label_badge}
  const LabelBadge({required this.label, required this.color, required this.background, super.key});

  /// The word in the pill.
  final String label;

  /// The color of [label].
  final Color color;

  /// The fill of the pill.
  final Color background;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!
        .copyWith(color: color, fontWeight: FontWeight.w600);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.small),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(label, style: style),
      ),
    );
  }
}

/// {@template recommended_badge}
/// A small "Recommended" pill that marks the option Flarness suggests.
/// {@endtemplate}
class RecommendedBadge extends StatelessWidget {
  /// {@macro recommended_badge}
  const RecommendedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LabelBadge(
      label: Localization.of(context).recommended,
      color: colors.ok,
      background: colors.okSoft,
    );
  }
}
