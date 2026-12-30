import 'package:flutter_code_agent/_core/acp/replayed_history.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/chat_transcript.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final at = DateTime(2026, 12, 31);

  ReplayedFrame frame(String kind, Map<String, Object?> update) => (
    kind: kind,
    message: <String, Object?>{
      'method': 'session/update',
      'params': <String, Object?>{
        'sessionId': 's',
        'update': <String, Object?>{'sessionUpdate': kind, ...update},
      },
    },
  );
  ReplayedFrame user(String text, {String? id, String? parent}) =>
      frame('user_message_chunk', <String, Object?>{
        'content': <String, Object?>{'type': 'text', 'text': text},
        'messageId': ?id,
        if (parent != null)
          '_meta': <String, Object?>{
            'claudeCode': <String, Object?>{'parentToolUseId': parent},
          },
      });
  ReplayedFrame agent(String text, {String? id}) => frame('agent_message_chunk', <String, Object?>{
    'content': <String, Object?>{'type': 'text', 'text': text},
    'messageId': ?id,
  });

  List<ChatItem> feed(List<ReplayedFrame> frames) =>
      ChatTranscript.fold(replayedHistory(frames, at: at));

  test('the words of the user are prompts, the rest is as the agent sent it', () {
    final events = replayedHistory(<ReplayedFrame>[
      user('fix the cart', id: '1'),
      agent('Done.', id: '2'),
      user('and the test', id: '3'),
    ], at: at);
    expect(
      events.map((event) => (event.seq, event.origin, event.kind)),
      <(int, SessionEventOrigin, String)>[
        (0, SessionEventOrigin.user, SessionEventKind.prompt),
        (1, SessionEventOrigin.agent, 'agent_message_chunk'),
        (2, SessionEventOrigin.user, SessionEventKind.prompt),
      ],
    );
    final items = ChatTranscript.fold(events);
    expect((items[0] as UserMessageItem).text, 'fix the cart');
    expect((items[1] as AgentMessageItem).text, 'Done.');
    expect((items[2] as UserMessageItem).text, 'and the test');
  });

  test('the parts of one message are one prompt', () {
    final items = feed(<ReplayedFrame>[
      user('look ', id: '1'),
      frame('user_message_chunk', <String, Object?>{
        'messageId': '1',
        'content': <String, Object?>{'type': 'image', 'mimeType': 'image/png', 'data': 'AA=='},
      }),
      user('another', id: '2'),
      agent('ok'),
      user('no '),
      user('ids'),
    ]);
    expect(items.whereType<UserMessageItem>().map((item) => item.text), <String>[
      'look ',
      'another',
      'no ids',
    ]);
    expect((items.first as UserMessageItem).images, hasLength(1));
  });

  test('what an agent told its subagent is not the user', () {
    expect(feed(<ReplayedFrame>[user('search', parent: 'call-1')]), isEmpty);
  });

  test('a prompt without content is none', () {
    expect(
      replayedHistory(<ReplayedFrame>[
        frame('user_message_chunk', const <String, Object?>{}),
      ], at: at),
      isEmpty,
    );
  });
}
