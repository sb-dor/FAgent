import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/prompt_history/models/earlier_messages.dart';
import 'package:material_ui/material_ui.dart';

/// {@template history_suggestions}
/// The [messages] sent before that match [query], over the message field; [highlighted] is the one
/// Enter takes. `null` messages are still being read.
/// {@endtemplate}
class HistorySuggestions extends StatelessWidget {
  /// {@macro history_suggestions}
  const HistorySuggestions({
    required this.messages,
    required this.query,
    required this.highlighted,
    required this.onSelected,
    super.key,
  });

  /// The latest first.
  final List<String>? messages;

  /// What the field holds.
  final String query;

  /// Index in [messages].
  final int highlighted;

  /// Called with the index of a clicked message.
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final small = Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.muted);
    final messages = this.messages;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Text(
              localization.historySearchTitle,
              style: small?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (messages != null && messages.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
              child: Text(localization.historySearchEmpty, style: small),
            ),
          for (final (index, message) in (messages ?? const <String>[]).indexed)
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                selected: index == highlighted,
                selectedTileColor: colors.accentSoft,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.small)),
                leading: const Icon(Icons.history, size: 18),
                title: Text(excerpt(message, query), maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () => onSelected(index),
              ),
            ),
        ],
      ),
    );
  }
}
