import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/chat/models/feed_grouping.dart';
import 'package:flutter_code_agent/chat/widgets/expandable_row.dart';
import 'package:flutter_code_agent/chat/widgets/tool_call_card.dart';
import 'package:material_ui/material_ui.dart';

/// {@template steps_row}
/// What the agent did between two messages as one row: how many steps and how they went. Expands
/// to them.
/// {@endtemplate}
class StepsRow extends StatelessWidget {
  /// {@macro steps_row}
  const StepsRow({required this.entry, required this.entryBuilder, super.key});

  /// The steps.
  final StepsEntry entry;

  /// Builds the row of one of them.
  final Widget Function(FeedEntry entry) entryBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ExpandableRow(
      header: Row(
        children: <Widget>[
          Icon(Icons.checklist, size: 16, color: colors.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              Localization.of(context).subagentSteps(entry.steps),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.muted),
            ),
          ),
          ToolStatusIcon(status: entry.status),
        ],
      ),
      // Built only while it is open: there can be hundreds of steps.
      body: Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: <Widget>[
            for (final step in entry.entries)
              KeyedSubtree(key: ValueKey<int>(step.seq), child: entryBuilder(step)),
          ],
        ),
      ),
    );
  }
}
