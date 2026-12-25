import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// {@template code_message}
/// A short message over the code, with an [icon] before it and an [action] behind it. Without an
/// action the pointer goes through it.
/// {@endtemplate}
class CodeMessage extends StatelessWidget {
  /// {@macro code_message}
  const CodeMessage({required this.text, this.icon, this.action, super.key});

  /// The message.
  final String text;

  /// A sign before the text.
  final Widget? icon;

  /// A button behind the text.
  final Widget? action;

  /// Around the text.
  static const EdgeInsets inset = EdgeInsets.symmetric(horizontal: 10, vertical: 6);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final action = this.action;
    return IgnorePointer(
      ignoring: action == null,
      child: Padding(
        // From the edges of a narrow editor.
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(AppRadius.small),
            boxShadow: <BoxShadow>[BoxShadow(color: colors.shadow, blurRadius: 6)],
          ),
          child: Padding(
            padding: action == null ? inset : inset.copyWith(right: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: <Widget>[
                ?icon,
                Flexible(
                  child: Text(
                    text,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.text),
                  ),
                ),
                // Tab is a key of the code; ⌘Z does the same.
                if (action != null) ExcludeFocus(child: action),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
