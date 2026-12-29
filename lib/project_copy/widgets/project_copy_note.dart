import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/error_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/project_copy/models/chat_place.dart';
import 'package:material_ui/material_ui.dart';

/// {@template project_copy_note}
/// Above the composer: why the copy was not made or removed, or what `flutter pub get` said in it.
/// Empty when there is nothing to say.
/// {@endtemplate}
class ProjectCopyNote extends StatelessWidget {
  /// {@macro project_copy_note}
  const ProjectCopyNote({required this.place, required this.onDismiss, super.key});

  /// Where the chat works.
  final ChatPlace place;

  /// Takes the note away.
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final (text, output) = switch (place) {
      ChatPlace(:final error?) => (errorText(localization, error), null),
      ChatPlace(:final warning?) => (localization.copyPubGetFailed, warning),
      _ => (null, null),
    };
    if (text == null) return const SizedBox.shrink();
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.text);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.warnSoft,
          borderRadius: BorderRadius.circular(AppRadius.medium),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Icon(Icons.call_split, size: 16, color: colors.warn),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 120),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 4,
                        children: <Widget>[
                          SelectableText(text, style: style),
                          if (output != null)
                            SelectableText(
                              output,
                              style: AppText.mono(context, size: 11).copyWith(color: colors.muted),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: onDismiss,
                icon: const Icon(Icons.close, size: 16),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
