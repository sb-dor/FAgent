import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// The box around the text fields of the app, with a [label] on its border or a [hint] inside,
/// and an [error] below.
InputDecoration outlinedInput(BuildContext context, {String? label, String? hint, String? error}) {
  final colors = context.colors;
  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadius.medium),
    borderSide: BorderSide(color: color),
  );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: error,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    enabledBorder: border(colors.border),
    disabledBorder: border(colors.border),
    focusedBorder: border(colors.accent),
    errorBorder: border(colors.danger),
    focusedErrorBorder: border(colors.danger),
  );
}
