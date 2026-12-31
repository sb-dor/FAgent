import 'package:flutter_code_agent/_core/constant/chat_constants.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// {@template composer_note}
/// A row above the message field, as wide as the field.
/// {@endtemplate}
class ComposerNote extends StatelessWidget {
  /// {@macro composer_note}
  const ComposerNote({required this.children, super.key});

  /// The row.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kChatColumnWidth),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.colors.surfaceAlt,
            borderRadius: BorderRadius.circular(AppRadius.medium),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
            child: Row(children: children),
          ),
        ),
      ),
    ),
  );
}
