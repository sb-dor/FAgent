import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:material_ui/material_ui.dart';

/// {@template commit_subjects}
/// The first lines of [count] commits, the newest first. [subjects] may hold fewer.
/// {@endtemplate}
class CommitSubjects extends StatelessWidget {
  /// {@macro commit_subjects}
  const CommitSubjects({required this.subjects, required this.count, super.key});

  /// The first lines.
  final List<String> subjects;

  /// How many commits there are.
  final int count;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(localization.pushCommits(count), style: small?.copyWith(color: colors.muted)),
        if (subjects.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 4),
            constraints: const BoxConstraints(maxHeight: 180),
            decoration: BoxDecoration(
              border: Border.all(color: colors.border),
              borderRadius: BorderRadius.circular(AppRadius.medium),
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: <Widget>[
                for (final subject in subjects)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      subject,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small?.copyWith(color: colors.text),
                    ),
                  ),
                if (count > subjects.length)
                  Text(
                    localization.pushMoreCommits(count - subjects.length),
                    style: small?.copyWith(color: colors.muted),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
