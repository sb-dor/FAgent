import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/feed_grouping.dart';
import 'package:flutter_code_agent/chat/models/tool_row_label.dart';
import 'package:flutter_code_agent/chat/widgets/expandable_row.dart';
import 'package:flutter_code_agent/chat/widgets/tool_call_card.dart';
import 'package:flutter_code_agent/chat/widgets/tool_path_text.dart';
import 'package:material_ui/material_ui.dart';

/// {@template subagent_row}
/// A subagent as one row: its task, the number of its steps and its state. Expands to what it did
/// and what it answered.
/// {@endtemplate}
class SubagentRow extends StatelessWidget {
  /// {@macro subagent_row}
  const SubagentRow({
    required this.entry,
    required this.entryBuilder,
    this.initiallyExpanded = false,
    super.key,
  });

  /// The subagent.
  final SubagentEntry entry;

  /// Builds the row of one of its steps.
  final Widget Function(FeedEntry entry) entryBuilder;

  /// Whether what it did starts open.
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ExpandableRow(
      initiallyExpanded: initiallyExpanded,
      header: Row(
        children: <Widget>[
          Icon(Icons.smart_toy_outlined, size: 16, color: colors.muted),
          const SizedBox(width: 8),
          Expanded(
            child: ToolPathText(label: toolRowLabel(title: entry.call.title, path: null)),
          ),
          const SizedBox(width: 8),
          Text(
            Localization.of(context).subagentSteps(entry.steps),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.muted),
          ),
          const SizedBox(width: 8),
          ToolStatusIcon(status: entry.status),
        ],
      ),
      body: _SubagentBody(entry: entry, entryBuilder: entryBuilder),
    );
  }
}

class _SubagentBody extends StatelessWidget {
  const _SubagentBody({required this.entry, required this.entryBuilder});

  final SubagentEntry entry;
  final Widget Function(FeedEntry entry) entryBuilder;

  @override
  Widget build(BuildContext context) {
    final call = entry.call;
    final texts = <Widget>[
      for (final content in call.content)
        if (content is ToolTextContent)
          SelectableText(content.text, style: Theme.of(context).textTheme.bodySmall),
      // The answer comes as text; the raw output repeats it.
      if (call.rawOutput case final output?
          when output.isNotEmpty && !call.content.any((content) => content is ToolTextContent))
        SelectableText(ToolCallCard.cutOutput(output), style: AppText.mono(context)),
    ];
    // Until the call ends its text is the task, afterwards the answer.
    final answered = call.status == 'completed' || call.status == 'failed';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: <Widget>[
        if (!answered) ...texts,
        for (final step in entry.entries)
          KeyedSubtree(key: ValueKey<int>(step.seq), child: entryBuilder(step)),
        if (answered) ...texts,
      ],
    );
  }
}
