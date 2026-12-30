import 'package:flutter/painting.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/feed_grouping.dart';
import 'package:flutter_code_agent/chat/models/feed_match.dart';
import 'package:flutter_code_agent/chat/models/mention_spans.dart';
import 'package:flutter_test/flutter_test.dart';

ToolCallItem _call(int seq, String kind, {String status = 'completed', int? parent}) =>
    ToolCallItem(
      seq,
      toolCallId: 't$seq',
      title: 'call $seq',
      kind: kind,
      status: status,
      parentToolCallId: parent == null ? null : 't$parent',
    );

PermissionItem _permission(int seq, int call, PermissionState state) => PermissionItem(
  seq,
  requestId: 'r$seq',
  title: 'may I',
  toolCallId: 't$call',
  options: const <PermissionOptionView>[],
  state: state,
);

void main() {
  group('the ways to show the feed', () {
    test('everything: reads stand apart, a subagent keeps its steps', () {
      final entries = groupFeed(<ChatItem>[
        _call(0, 'read'),
        _call(1, 'read'),
        _call(2, 'think'),
        _call(3, 'read', parent: 2),
        _call(4, 'read', parent: 2),
      ], view: FeedView.everything);

      expect(entries.map((e) => e.runtimeType), <Type>[SingleEntry, SingleEntry, SubagentEntry]);
      expect((entries[2] as SubagentEntry).entries, hasLength(2));
    });

    test('only the answers: what is between them is one row', () {
      final entries = groupFeed(<ChatItem>[
        const UserMessageItem(0, text: 'go'),
        const AgentThoughtItem(1, text: 'hm'),
        _call(2, 'read'),
        _call(3, 'read'),
        const PlanItem(4, entries: <PlanEntry>[]),
        _call(5, 'think'),
        _call(6, 'read', parent: 5),
        const AgentMessageItem(7, text: 'done'),
        const TurnFilesItem(8, files: <TurnFile>[]),
        const TurnEndItem(9, stopReason: 'end_turn'),
      ], view: FeedView.answers);

      expect(entries.map((e) => e.runtimeType), <Type>[
        SingleEntry,
        StepsEntry,
        SingleEntry,
        SingleEntry,
        SingleEntry,
      ]);
      final steps = entries[1] as StepsEntry;
      expect(steps.seq, 1);
      // The thought, two reads, the plan, the subagent and its read.
      expect(steps.steps, 6);
      expect(steps.entries.map((e) => e.runtimeType), <Type>[
        SingleEntry,
        ReadGroupEntry,
        SingleEntry,
        SubagentEntry,
      ]);
      expect(steps.status, 'completed');
    });

    test('only the answers: what waits for the user and problems are seen', () {
      List<Type> types(ChatItem item) => groupFeed(<ChatItem>[
        _call(0, 'edit'),
        item,
        _call(9, 'edit'),
      ], view: FeedView.answers).map((e) => e.runtimeType).toList();

      const apart = <Type>[StepsEntry, SingleEntry, StepsEntry];
      expect(types(_permission(1, 0, PermissionState.pending)), apart);
      expect(types(const SystemItem(1, type: 'error', message: 'no')), apart);
      expect(types(_permission(1, 0, PermissionState.selected)), <Type>[StepsEntry]);
    });

    test('the row of steps runs while one of them does, and tells a failure', () {
      String status(List<String> statuses) =>
          (groupFeed(<ChatItem>[
                    for (final (index, status) in statuses.indexed)
                      _call(index, 'edit', status: status),
                  ], view: FeedView.answers).single
                  as StepsEntry)
              .status;

      expect(status(<String>['failed', 'in_progress']), 'in_progress');
      expect(status(<String>['failed', 'completed']), 'failed');
      expect(status(<String>['completed']), 'completed');
    });

    test('a step is found by the row it is folded in', () {
      final entries = groupFeed(<ChatItem>[
        _call(0, 'edit'),
        _call(1, 'edit'),
      ], view: FeedView.answers);
      expect(findInFeed(entries, 'call 1').single.seq, 0);
    });

    test('⌃O goes round', () {
      expect(FeedView.normal.next, FeedView.everything);
      expect(FeedView.everything.next, FeedView.answers);
      expect(FeedView.answers.next, FeedView.normal);
    });
  });

  group('groupFeed', () {
    test('consecutive reads collapse into one group', () {
      final entries = groupFeed(<ChatItem>[
        _call(0, 'read'),
        _call(1, 'read'),
        _call(2, 'read'),
        _call(3, 'edit'),
        _call(4, 'read'),
      ]);

      expect(entries, hasLength(3));
      expect((entries[0] as ReadGroupEntry).calls, hasLength(3));
      expect((entries[1] as SingleEntry).item.seq, 3);
      expect((entries[2] as SingleEntry).item.seq, 4);
    });

    test('a failed read is not grouped', () {
      final entries = groupFeed(<ChatItem>[
        _call(0, 'read'),
        _call(1, 'read', status: 'failed'),
        _call(2, 'read'),
        _call(3, 'read'),
      ]);

      expect(entries.map((e) => e.runtimeType), <Type>[SingleEntry, SingleEntry, ReadGroupEntry]);
      expect((entries[2] as ReadGroupEntry).calls.map((c) => c.seq), <int>[2, 3]);
    });

    test('another item between reads breaks the group', () {
      final entries = groupFeed(<ChatItem>[
        _call(0, 'read'),
        const AgentMessageItem(1, text: 'hm'),
        _call(2, 'read'),
      ]);

      expect(entries.every((e) => e is SingleEntry), isTrue);
    });
  });

  group('subagents', () {
    test('their calls fold under the call that started them', () {
      final entries = groupFeed(<ChatItem>[
        _call(0, 'think'),
        _call(1, 'search', parent: 0),
        const AgentMessageItem(2, text: 'meanwhile'),
        _call(3, 'execute', parent: 0),
      ]);

      expect(entries, hasLength(2));
      final group = entries.first as SubagentEntry;
      expect(group.seq, 0);
      expect(group.steps, 2);
      expect(group.entries.map((entry) => entry.seq), <int>[1, 3]);
      expect((entries.last as SingleEntry).item.seq, 2);
    });

    test('reads of a subagent fold inside the group', () {
      final group =
          groupFeed(<ChatItem>[
                _call(0, 'think'),
                _call(1, 'read', parent: 0),
                _call(2, 'read', parent: 0),
              ]).single
              as SubagentEntry;

      expect(group.entries.single, isA<ReadGroupEntry>());
      expect(group.steps, 2);
    });

    test('two subagents at the same time stay apart', () {
      final entries = groupFeed(<ChatItem>[
        _call(0, 'think'),
        _call(1, 'think'),
        _call(2, 'read', parent: 0),
        _call(3, 'read', parent: 1),
        _call(4, 'read', parent: 0),
      ]).cast<SubagentEntry>();

      expect(entries.map((entry) => entry.steps), <int>[2, 1]);
    });

    test('a subagent of a subagent is a group in the group and counts for both', () {
      final outer =
          groupFeed(<ChatItem>[
                _call(0, 'think'),
                _call(1, 'think', parent: 0),
                _call(2, 'search', parent: 1),
              ]).single
              as SubagentEntry;

      expect(outer.steps, 2);
      expect((outer.entries.single as SubagentEntry).steps, 1);
    });

    test('a group runs while its call or one inside it runs', () {
      SubagentEntry group(String own, String inner) =>
          groupFeed(<ChatItem>[
                _call(0, 'think', status: own),
                _call(1, 'think', parent: 0),
                _call(2, 'search', parent: 1, status: inner),
              ]).single
              as SubagentEntry;

      expect(group('completed', 'completed').status, 'completed');
      expect(group('in_progress', 'completed').status, 'in_progress');
      expect(group('completed', 'in_progress').status, 'in_progress');
      expect(group('failed', 'pending').status, 'failed');
      expect(group('completed', 'failed').status, 'completed');
    });

    test('a request of a subagent waits in the chat and moves into the group once answered', () {
      List<FeedEntry> feed(PermissionState state) => groupFeed(<ChatItem>[
        _call(0, 'think'),
        _call(1, 'execute', parent: 0),
        _permission(2, 1, state),
      ]);

      expect(feed(PermissionState.pending).map((e) => e.seq), <int>[0, 2]);
      final group = feed(PermissionState.selected).single as SubagentEntry;
      expect(group.entries.map((e) => e.seq), <int>[1, 2]);
      expect(group.steps, 1);
    });

    test('an answered request of the agent itself stays where it is', () {
      final entries = groupFeed(<ChatItem>[
        _call(0, 'execute'),
        _permission(1, 0, PermissionState.selected),
      ]);

      expect(entries, hasLength(2));
    });

    test('a call whose parent is not in the journal stays in the chat', () {
      expect(groupFeed(<ChatItem>[_call(1, 'edit', parent: 0)]).single, isA<SingleEntry>());
    });

    test('calls that name each other or themselves are not lost', () {
      final entries = groupFeed(<ChatItem>[
        _call(0, 'edit', parent: 0),
        _call(1, 'edit', parent: 2),
        _call(2, 'edit', parent: 1),
      ]);

      expect(entries.map((e) => e.seq), containsAll(<int>[0]));
      expect(entries.fold<int>(0, (sum, e) => sum + (e is SubagentEntry ? 1 + e.steps : 1)), 3);
    });
  });

  group('mentionSpans', () {
    const pill = TextStyle(backgroundColor: Color(0xFF123456));

    test('a known mention becomes a pill, the text around it stays plain', () {
      final spans = mentionSpans('fix @lib/a.dart now', <String>[
        'file:///p/lib/a.dart',
      ], pill: pill);

      expect(spans, hasLength(3));
      expect((spans[0] as TextSpan).text, 'fix ');
      expect((spans[1] as TextSpan).text, '@lib/a.dart');
      expect((spans[1] as TextSpan).style?.backgroundColor, const Color(0xFF123456));
      expect((spans[2] as TextSpan).text, ' now');
      expect((spans[0] as TextSpan).style, isNull);
    });

    test('an @ that matches no attached file stays plain text', () {
      final spans = mentionSpans('mail @bob now', <String>['file:///p/lib/a.dart'], pill: pill);

      expect(spans.map((s) => (s as TextSpan).text).join(), 'mail @bob now');
      expect(spans.every((s) => (s as TextSpan).style == null), isTrue);
    });

    test('a path that only shares a suffix with a URI is not a mention', () {
      final spans = mentionSpans('@a.dart', <String>['file:///p/lib/xa.dart'], pill: pill);

      expect(spans.single, isA<TextSpan>().having((s) => s.style, 'style', isNull));
    });

    List<String> pills(String text, String path) => <String>[
      for (final span in mentionSpans(text, <String>[Uri.file(path).toString()], pill: pill))
        if ((span as TextSpan).style != null) span.text!,
    ];

    test('a path with a space is matched through its encoded URI', () {
      expect(pills('see @lib/a b.dart!', '/p/lib/a b.dart'), <String>['@lib/a b.dart']);
    });

    test('a non-ASCII (Cyrillic) path is matched', () {
      expect(pills('открой @lib/экран.dart', '/p/lib/экран.dart'), <String>['@lib/экран.dart']);
    });

    test('# and % in a name are matched', () {
      expect(pills('@lib/a#1%.dart', '/p/lib/a#1%.dart'), <String>['@lib/a#1%.dart']);
    });

    test('trailing punctuation stays outside the pill', () {
      final spans = mentionSpans('see @lib/a.dart, ok', <String>[
        'file:///p/lib/a.dart',
      ], pill: pill);

      expect(spans.map((s) => (s as TextSpan).text), <String?>['see ', '@lib/a.dart', ', ok']);
    });

    test('an @ inside the file name is part of the path', () {
      expect(pills('@assets/Icon@2x.png.', '/p/assets/Icon@2x.png'), <String>[
        '@assets/Icon@2x.png',
      ]);
    });

    test('foo@path is not a mention', () {
      expect(pills('foo@lib/a.dart', '/p/lib/a.dart'), isEmpty);
    });
  });
}
