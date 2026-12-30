import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:meta/meta.dart';

/// One row of the feed: a single item or several folded together.
@immutable
sealed class FeedEntry {
  const FeedEntry();

  /// Stable list key: `seq` of the first item.
  int get seq;
}

/// A feed item shown as is.
final class SingleEntry extends FeedEntry {
  /// Creates an entry for [item].
  const SingleEntry(this.item);

  /// The item.
  final ChatItem item;

  @override
  int get seq => item.seq;
}

/// Two or more consecutive file reads shown as one row.
final class ReadGroupEntry extends FeedEntry {
  /// Creates a group of [calls].
  const ReadGroupEntry(this.calls);

  /// The read calls, in order.
  final List<ToolCallItem> calls;

  @override
  int get seq => calls.first.seq;
}

/// The call that started a subagent and what the subagent did, shown as one row.
final class SubagentEntry extends FeedEntry {
  /// Creates the group of [call].
  const SubagentEntry(this.call, this.entries);

  /// The call that started the subagent.
  final ToolCallItem call;

  /// What the subagent did, in order; a subagent of its own is a [SubagentEntry] again.
  final List<FeedEntry> entries;

  @override
  int get seq => call.seq;

  /// Number of calls the subagent made, with those of its own subagents.
  int get steps => <int>[
    for (final entry in entries)
      switch (entry) {
        SingleEntry(:final item) => item is ToolCallItem ? 1 : 0,
        ReadGroupEntry(:final calls) => calls.length,
        SubagentEntry(:final steps) => steps + 1,
        StepsEntry(:final steps) => steps,
      },
  ].fold(0, (sum, steps) => sum + steps);

  /// The status of [call], but a subagent in the background still runs after its call has ended:
  /// `in_progress` while something inside does.
  String get status =>
      call.status == 'completed' && entries.any(_runs) ? 'in_progress' : call.status;
}

/// What the agent did between two messages, shown as one row ([FeedView.answers]).
final class StepsEntry extends FeedEntry {
  /// Creates the row of [entries].
  const StepsEntry(this.entries);

  /// The rows it stands for, in order.
  final List<FeedEntry> entries;

  @override
  int get seq => entries.first.seq;

  /// How many there are, with the calls of subagents.
  int get steps => <int>[
    for (final entry in entries)
      switch (entry) {
        SingleEntry() => 1,
        ReadGroupEntry(:final calls) => calls.length,
        SubagentEntry(:final steps) => steps + 1,
        StepsEntry(:final steps) => steps,
      },
  ].fold(0, (sum, steps) => sum + steps);

  /// `in_progress` while one of them runs, `failed` when one failed, else `completed`.
  String get status {
    if (entries.any(_runs)) return 'in_progress';
    final failed = entries.any(
      (entry) => switch (entry) {
        SingleEntry(item: ToolCallItem(:final status)) ||
        SubagentEntry(:final status) => status == 'failed',
        _ => false,
      },
    );
    return failed ? 'failed' : 'completed';
  }
}

bool _runs(FeedEntry entry) => switch (entry) {
  SingleEntry(:final item) => item is ToolCallItem && _isOpen(item.status),
  ReadGroupEntry(:final calls) => calls.any((call) => _isOpen(call.status)),
  SubagentEntry(:final status) || StepsEntry(:final status) => _isOpen(status),
};

bool _isOpen(String status) => status != 'completed' && status != 'failed';

bool _isGroupableRead(ChatItem item) =>
    item is ToolCallItem && item.kind == 'read' && item.status != 'failed';

/// The rows of the feed.
///
/// What a subagent did goes under the call that started it ([SubagentEntry]); a permission request
/// of a subagent only once it is answered, as it has to be seen until then. Runs of 2+ consecutive
/// successful `read` tool calls fold into a [ReadGroupEntry], but not to show
/// [FeedView.everything]. Every other item stays a [SingleEntry]. For [FeedView.answers] the rows
/// between what the user reads or answers fold into a [StepsEntry].
List<FeedEntry> groupFeed(List<ChatItem> items, {FeedView view = FeedView.normal}) {
  final entries = _group(items, foldReads: view != FeedView.everything);
  return view == FeedView.answers ? _foldSteps(entries) : entries;
}

List<FeedEntry> _foldSteps(List<FeedEntry> entries) {
  final folded = <FeedEntry>[];
  var steps = <FeedEntry>[];
  void close() {
    if (steps.isNotEmpty) folded.add(StepsEntry(steps));
    steps = <FeedEntry>[];
  }

  for (final entry in entries) {
    if (_isStep(entry)) {
      steps.add(entry);
    } else {
      close();
      folded.add(entry);
    }
  }
  close();
  return folded;
}

bool _isStep(FeedEntry entry) => switch (entry) {
  SingleEntry(:final item) => switch (item) {
    AgentThoughtItem() || ToolCallItem() || PlanItem() => true,
    PermissionItem(:final state) => state != PermissionState.pending,
    _ => false,
  },
  ReadGroupEntry() || SubagentEntry() || StepsEntry() => true,
};

List<FeedEntry> _group(List<ChatItem> items, {required bool foldReads}) {
  final calls = <String, ToolCallItem>{
    for (final item in items)
      if (item is ToolCallItem) item.toolCallId: item,
  };
  if (calls.values.every((call) => call.parentToolCallId == null)) {
    return _entries(items, const <String, List<ChatItem>>{}, foldReads: foldReads);
  }
  final own = <ChatItem>[];
  final byParent = <String, List<ChatItem>>{};
  for (final item in items) {
    final parent = switch (item) {
      ToolCallItem() => _parentOf(item, calls),
      PermissionItem(:final toolCallId, :final state) when state != PermissionState.pending =>
        switch (calls[toolCallId]) {
          final ToolCallItem call => _parentOf(call, calls),
          null => null,
        },
      _ => null,
    };
    (parent == null ? own : byParent[parent] ??= <ChatItem>[]).add(item);
  }
  return _entries(own, byParent, foldReads: foldReads);
}

/// The known call that started the subagent of [call]. `null` also when the calls name each other
/// in a circle: nothing would show them then.
String? _parentOf(ToolCallItem call, Map<String, ToolCallItem> calls) {
  final parent = call.parentToolCallId;
  if (!calls.containsKey(parent)) return null;
  final seen = <String>{call.toolCallId};
  for (var next = parent; next != null; next = calls[next]?.parentToolCallId) {
    if (!seen.add(next)) return null;
  }
  return parent;
}

List<FeedEntry> _entries(
  List<ChatItem> items,
  Map<String, List<ChatItem>> byParent, {
  required bool foldReads,
}) {
  final entries = <FeedEntry>[];
  bool startsSubagent(ChatItem item) =>
      item is ToolCallItem && byParent.containsKey(item.toolCallId);
  bool isRead(ChatItem item) => foldReads && _isGroupableRead(item) && !startsSubagent(item);
  var i = 0;
  while (i < items.length) {
    var end = i;
    if (isRead(items[i])) {
      while (end + 1 < items.length && isRead(items[end + 1])) {
        end++;
      }
    }
    if (end > i) {
      entries.add(ReadGroupEntry(items.sublist(i, end + 1).cast<ToolCallItem>()));
    } else if (items[i] case final ToolCallItem call when startsSubagent(call)) {
      entries.add(
        SubagentEntry(call, _entries(byParent[call.toolCallId]!, byParent, foldReads: foldReads)),
      );
    } else {
      entries.add(SingleEntry(items[i]));
    }
    i = end + 1;
  }
  return entries;
}
