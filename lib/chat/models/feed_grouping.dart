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
      },
  ].fold(0, (sum, steps) => sum + steps);

  /// The status of [call], but a subagent in the background still runs after its call has ended:
  /// `in_progress` while something inside does.
  String get status =>
      call.status == 'completed' && entries.any(_runs) ? 'in_progress' : call.status;

  static bool _runs(FeedEntry entry) => switch (entry) {
    SingleEntry(:final item) => item is ToolCallItem && _isOpen(item.status),
    ReadGroupEntry(:final calls) => calls.any((call) => _isOpen(call.status)),
    SubagentEntry(:final status) => _isOpen(status),
  };

  static bool _isOpen(String status) => status != 'completed' && status != 'failed';
}

bool _isGroupableRead(ChatItem item) =>
    item is ToolCallItem && item.kind == 'read' && item.status != 'failed';

/// The rows of the feed.
///
/// What a subagent did goes under the call that started it ([SubagentEntry]); a permission request
/// of a subagent only once it is answered, as it has to be seen until then. Runs of 2+ consecutive
/// successful `read` tool calls fold into a [ReadGroupEntry]. Every other item stays a
/// [SingleEntry].
List<FeedEntry> groupFeed(List<ChatItem> items) {
  final calls = <String, ToolCallItem>{
    for (final item in items)
      if (item is ToolCallItem) item.toolCallId: item,
  };
  if (calls.values.every((call) => call.parentToolCallId == null)) {
    return _entries(items, const <String, List<ChatItem>>{});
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
  return _entries(own, byParent);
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

List<FeedEntry> _entries(List<ChatItem> items, Map<String, List<ChatItem>> byParent) {
  final entries = <FeedEntry>[];
  bool startsSubagent(ChatItem item) =>
      item is ToolCallItem && byParent.containsKey(item.toolCallId);
  bool isRead(ChatItem item) => _isGroupableRead(item) && !startsSubagent(item);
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
      entries.add(SubagentEntry(call, _entries(byParent[call.toolCallId]!, byParent)));
    } else {
      entries.add(SingleEntry(items[i]));
    }
    i = end + 1;
  }
  return entries;
}
