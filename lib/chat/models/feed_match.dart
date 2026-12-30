import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/feed_grouping.dart';
import 'package:flutter_code_agent/chat/models/tool_row_label.dart';
import 'package:meta/meta.dart';

/// {@template feed_match}
/// A row of the feed that has what the user looks for.
/// {@endtemplate}
@immutable
final class FeedMatch {
  /// {@macro feed_match}
  const FeedMatch(this.seq, {this.position = 0});

  /// `seq` of the row ([FeedEntry.seq]).
  final int seq;

  /// How far down the row it is about, from 0 to 1: a message can be longer than the window.
  final double position;

  @override
  bool operator ==(Object other) =>
      other is FeedMatch && other.seq == seq && other.position == position;

  @override
  int get hashCode => Object.hash(seq, position);

  @override
  String toString() => 'FeedMatch($seq, $position)';
}

/// The rows of [entries] that contain [query] in any case, the newest first.
///
/// Looks through messages, the titles and files of tool calls (relative to [projectRoot], as they
/// are shown), requests and the plan; not through thoughts and the output of tools, which are
/// folded away.
List<FeedMatch> findInFeed(List<FeedEntry> entries, String query, {String? projectRoot}) {
  final wanted = query.toLowerCase();
  if (wanted.isEmpty) return const <FeedMatch>[];
  return <FeedMatch>[
    for (final entry in entries.reversed)
      if (_positionIn(entry, wanted, projectRoot) case final position?)
        FeedMatch(entry.seq, position: position),
  ];
}

double? _positionIn(FeedEntry entry, String wanted, String? root) {
  if (entry case SingleEntry(item: UserMessageItem(:final text) || AgentMessageItem(:final text))) {
    final at = text.toLowerCase().indexOf(wanted);
    return at == -1 ? null : at / text.length;
  }
  return _textsOf(entry, root).any((text) => text.toLowerCase().contains(wanted)) ? 0 : null;
}

Iterable<String> _textsOf(FeedEntry entry, String? root) => switch (entry) {
  SingleEntry(:final item) => _textsOfItem(item, root),
  ReadGroupEntry(:final calls) => calls.expand((call) => _textsOfItem(call, root)),
  SubagentEntry(:final call, :final entries) => _textsOfItem(
    call,
    root,
  ).followedBy(entries.expand((entry) => _textsOf(entry, root))),
  StepsEntry(:final entries) => entries.expand((entry) => _textsOf(entry, root)),
};

Iterable<String> _textsOfItem(ChatItem item, String? root) => switch (item) {
  UserMessageItem(:final text) || AgentMessageItem(:final text) => <String>[text],
  ToolCallItem(:final title, :final locations) => <String>[
    _titleOf(title, locations.firstOrNull, root),
    for (final path in locations) relativeToRoot(path, root),
  ],
  PlanItem(:final entries) => entries.map((entry) => entry.content),
  PermissionItem(:final title, :final command) => <String>[command ?? title],
  QuestionItem(:final form) => <String>[form.message],
  SystemItem(:final message) => <String>[?message],
  _ => const <String>[],
};

/// [title] without the path that the row shows apart from it.
String _titleOf(String title, String? path, String? root) =>
    toolRowLabel(title: title, path: path, projectRoot: root).title ?? '';
