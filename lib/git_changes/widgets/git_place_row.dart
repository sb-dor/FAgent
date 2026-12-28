import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:material_ui/material_ui.dart';

/// {@template git_place_row}
/// A name and a branch or address in mono: where something goes.
/// {@endtemplate}
class GitPlaceRow extends StatelessWidget {
  /// {@macro git_place_row}
  const GitPlaceRow({required this.label, required this.value, super.key});

  /// What [value] is.
  final String label;

  /// The branch or address.
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: <Widget>[
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.muted),
          ),
        ),
        Expanded(child: SelectableText(value, maxLines: 1, style: AppText.mono(context))),
      ],
    ),
  );
}
