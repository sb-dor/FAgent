import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/label_badge.dart';
import 'package:material_ui/material_ui.dart';

/// {@template preview_badge}
/// A small "Preview" pill that marks a screen or feature as not final.
/// {@endtemplate}
class PreviewBadge extends StatelessWidget {
  /// {@macro preview_badge}
  const PreviewBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LabelBadge(
      label: Localization.of(context).preview,
      color: colors.accent,
      background: colors.accentSoft,
    );
  }
}
