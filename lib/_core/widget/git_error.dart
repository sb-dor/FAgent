import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/localization/error_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:material_ui/material_ui.dart';

/// {@template git_error}
/// Why a git command of the user failed: [title], then the output of git and its hooks as it is.
/// Any other [error] is a sentence.
/// {@endtemplate}
class GitError extends StatelessWidget {
  /// {@macro git_error}
  const GitError({required this.title, required this.error, super.key});

  /// What did not work, above the output.
  final String title;

  /// The failure.
  final Object? error;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.danger);
    return switch (error) {
      GitFailedException(:final output) when output.isNotEmpty => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(title, style: style),
          const SizedBox(height: 4),
          Container(
            constraints: const BoxConstraints(maxHeight: 160),
            decoration: BoxDecoration(
              color: colors.bg,
              border: Border.all(color: colors.border),
              borderRadius: BorderRadius.circular(AppRadius.small),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(8),
              child: SelectableText(output, style: AppText.mono(context, size: 11)),
            ),
          ),
        ],
      ),
      _ => SelectableText(errorText(Localization.of(context), error), style: style),
    };
  }
}
