import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/composer_note.dart';
import 'package:material_ui/material_ui.dart';

/// {@template shell_command_bar}
/// Above the message field while a command of the user runs: which one, and a button that stops it.
/// {@endtemplate}
class ShellCommandBar extends StatelessWidget {
  /// {@macro shell_command_bar}
  const ShellCommandBar({required this.command, required this.onStop, super.key});

  /// What runs.
  final String command;

  /// Ends it.
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ComposerNote(
      children: <Widget>[
        const SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            command,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.text, fontFamily: AppText.monoFamily),
          ),
        ),
        IconButton(
          tooltip: Localization.of(context).shellCommandStop,
          iconSize: 16,
          onPressed: onStop,
          icon: const Icon(Icons.stop_rounded),
        ),
      ],
    );
  }
}
