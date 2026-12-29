import 'dart:convert';
import 'dart:io';

import 'package:flutter_code_agent/_core/acp/session_context.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/chat_transcript.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';
import 'package:flutter_test/flutter_test.dart';

/// Turns a recorded fixture into journal events the way AgentHub writes them.
List<SessionEvent> _fixture(String name) {
  final events = <SessionEvent>[];
  for (final line in File('test/fixtures/acp/$name.ndjson').readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    final entry = jsonDecode(line) as Map<String, Object?>;
    final payload = (entry['payload']! as Map).cast<String, Object?>();
    final params = (payload['params'] as Map?)?.cast<String, Object?>();
    final (origin, kind, body) = switch (payload['method']) {
      'session/prompt' => (SessionEventOrigin.user, SessionEventKind.prompt, params!),
      'session/request_permission' => (
        SessionEventOrigin.agent,
        SessionEventKind.permissionRequest,
        <String, Object?>{'requestId': 'fixture#1#${payload['id']}', 'params': params},
      ),
      _ => (SessionEventOrigin.agent, '${(params?['update'] as Map?)?['sessionUpdate']}', payload),
    };
    events.add(
      SessionEvent(
        seq: events.length,
        origin: origin,
        kind: kind,
        payload: body,
        createdAt: DateTime(2026),
      ),
    );
  }
  return events;
}

SessionEvent _update(int seq, Map<String, Object?> update) => SessionEvent(
  seq: seq,
  origin: SessionEventOrigin.agent,
  kind: '${update['sessionUpdate']}',
  payload: <String, Object?>{
    'method': 'session/update',
    'params': <String, Object?>{'sessionId': 's', 'update': update},
  },
  createdAt: DateTime(2026),
);

SessionEvent _app(int seq, String kind, Map<String, Object?> payload) => SessionEvent(
  seq: seq,
  origin: SessionEventOrigin.app,
  kind: kind,
  payload: payload,
  createdAt: DateTime(2026),
);

Map<String, Object?> _chunk(String text, {String? id, bool thought = false}) => <String, Object?>{
  'sessionUpdate': thought ? 'agent_thought_chunk' : 'agent_message_chunk',
  'content': <String, Object?>{'type': 'text', 'text': text},
  'messageId': ?id,
};

void main() {
  group('recorded Claude sessions', () {
    test('a simple turn is a user message and one agent message', () {
      final items = ChatTranscript.fold(_fixture('simple_turn'));

      expect(items.map((i) => i.runtimeType), <Type>[UserMessageItem, AgentMessageItem]);
      expect((items.last as AgentMessageItem).text.toLowerCase(), contains('pong'));
    });

    test('an edit is one tool call with its diff, a permission card and the reply', () {
      final events = _fixture('edit_file');
      final requestId = events
          .firstWhere((e) => e.kind == SessionEventKind.permissionRequest)
          .payload['requestId']!;
      events.add(
        _app(events.length, SessionEventKind.permissionResolution, <String, Object?>{
          'requestId': requestId,
          'outcome': 'selected',
          'optionId': 'allow-once',
        }),
      );

      final items = ChatTranscript.fold(events);

      expect(items.map((i) => i.runtimeType), <Type>[
        UserMessageItem,
        ToolCallItem,
        PermissionItem,
        AgentMessageItem,
      ]);
      final tool = items[1] as ToolCallItem;
      expect(tool.status, 'completed');
      expect(tool.title, startsWith('Write '));
      expect(tool.diffs.single.oldText, isNull);
      expect(tool.diffs.single.newText, 'hi');
      expect(tool.rawOutput, contains('File created successfully'));
      final permission = items[2] as PermissionItem;
      expect(permission.state, PermissionState.selected);
      expect(permission.selectedOptionId, 'allow-once');
      expect(permission.diffs.single.path, endsWith('hello.txt'));
      expect(permission.options.first.allows, isTrue);
      expect(
        (items.last as AgentMessageItem).text,
        startsWith('I created `hello.txt` in the current directory'),
      );
    });
  });

  test('chunks merge per messageId and a new id starts a new message', () {
    final items = ChatTranscript.fold(<SessionEvent>[
      _update(0, _chunk('Hel', id: 'a')),
      _update(1, _chunk('lo', id: 'a')),
      _update(2, _chunk('thinking', id: 'a', thought: true)),
      _update(3, _chunk('Second', id: 'b')),
      _update(4, _chunk(' part', id: 'b')),
    ]);

    expect(items, hasLength(3));
    expect((items[0] as AgentMessageItem).text, 'Hello');
    expect((items[1] as AgentThoughtItem).text, 'thinking');
    expect((items[2] as AgentMessageItem).text, 'Second part');
  });

  test('thought duration comes from the chunk times', () {
    final start = DateTime(2026);
    SessionEvent at(int seq, int seconds, Map<String, Object?> update) => SessionEvent(
      seq: seq,
      origin: SessionEventOrigin.agent,
      kind: '${update['sessionUpdate']}',
      payload: <String, Object?>{
        'method': 'session/update',
        'params': <String, Object?>{'sessionId': 's', 'update': update},
      },
      createdAt: start.add(Duration(seconds: seconds)),
    );

    final items = ChatTranscript.fold(<SessionEvent>[
      at(0, 0, _chunk('a', id: 't1', thought: true)),
      at(1, 5, _chunk('b', id: 't1', thought: true)),
      at(2, 12, _chunk('c', id: 't1', thought: true)),
      at(3, 13, _chunk('single', id: 't2', thought: true)),
    ]);

    expect((items[0] as AgentThoughtItem).duration, const Duration(seconds: 12));
    expect((items[1] as AgentThoughtItem).duration, isNull);
  });

  test('a plan is updated in place within a turn', () {
    Map<String, Object?> plan(String status) => <String, Object?>{
      'sessionUpdate': 'plan',
      'entries': <Object?>[
        <String, Object?>{'content': 'Write tests', 'status': status, 'priority': 'high'},
      ],
    };
    final items = ChatTranscript.fold(<SessionEvent>[
      _update(0, plan('pending')),
      _update(1, _chunk('working')),
      _update(2, plan('completed')),
    ]);

    expect(items.map((i) => i.runtimeType), <Type>[PlanItem, AgentMessageItem]);
    expect((items.first as PlanItem).entries.single.status, 'completed');
  });

  group('questions', () {
    const request = <String, Object?>{
      'requestId': 'claude#1#8',
      'params': <String, Object?>{
        'mode': 'form',
        'message': 'Which one?',
        'requestedSchema': <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'q': <String, Object?>{
              'type': 'string',
              'oneOf': <Object?>[
                <String, Object?>{'const': 'a', 'title': 'a'},
              ],
            },
          },
        },
      },
    };
    QuestionItem fold(Map<String, Object?>? resolution, {bool open = false}) =>
        ChatTranscript.fold(
              <SessionEvent>[
                _app(0, SessionEventKind.questionRequest, request),
                if (resolution != null)
                  _app(1, SessionEventKind.questionResolution, <String, Object?>{
                    'requestId': 'claude#1#8',
                    ...resolution,
                  }),
              ],
              openPermissionIds: <String>{if (open) 'claude#1#8'},
            ).single
            as QuestionItem;

    test('an open one waits, one of an earlier run is stale', () {
      expect(fold(null, open: true).state, QuestionState.pending);
      expect(fold(null, open: true).form.fields.single.key, 'q');
      expect(fold(null).state, QuestionState.stale);
    });

    test('the end of a question is kept with its answers', () {
      final answered = fold(const <String, Object?>{
        'outcome': 'answered',
        'content': <String, Object?>{'q': 'a'},
      });
      expect(answered.state, QuestionState.answered);
      expect(answered.answers, <String, Object?>{'q': 'a'});
      for (final (outcome, state) in <(String, QuestionState)>[
        ('skipped', QuestionState.skipped),
        ('cancelled', QuestionState.cancelled),
        ('unsupported', QuestionState.unsupported),
      ]) {
        expect(fold(<String, Object?>{'outcome': outcome}).state, state);
      }
    });

    test('an id used again in a later run closes the request left open in the earlier one', () {
      const permission = <String, Object?>{
        'requestId': 'claude#1#8',
        'params': <String, Object?>{
          'toolCall': <String, Object?>{'toolCallId': 't', 'title': 'Run tests'},
          'options': <Object?>[
            <String, Object?>{'optionId': 'allow', 'name': 'Allow', 'kind': 'allow_once'},
          ],
        },
      };
      List<Object> states(List<(String, Map<String, Object?>)> events) => <Object>[
        for (final item in ChatTranscript.fold(
          <SessionEvent>[
            for (final (seq, (kind, payload)) in events.indexed) _app(seq, kind, payload),
          ],
          openPermissionIds: const <String>{'claude#1#8'},
        ))
          if (item is QuestionItem) item.state else (item as PermissionItem).state,
      ];
      const question = (SessionEventKind.questionRequest, request);
      const asked = (SessionEventKind.permissionRequest, permission);

      expect(states(const [question, question]), <Object>[
        QuestionState.stale,
        QuestionState.pending,
      ]);
      expect(states(const [asked, asked]), <Object>[
        PermissionState.stale,
        PermissionState.pending,
      ]);
      expect(states(const [asked, question]), <Object>[
        PermissionState.stale,
        QuestionState.pending,
      ]);
      expect(
        states(const [
          question,
          question,
          (
            SessionEventKind.questionResolution,
            <String, Object?>{'requestId': 'claude#1#8', 'outcome': 'skipped'},
          ),
        ]),
        <Object>[QuestionState.stale, QuestionState.skipped],
      );
    });

    test('a form the app cannot read still shows its message', () {
      final item =
          ChatTranscript.fold(<SessionEvent>[
                _app(0, SessionEventKind.questionRequest, const <String, Object?>{
                  'requestId': 'r',
                  'params': <String, Object?>{'mode': 'url', 'message': 'Open this'},
                }),
              ]).single
              as QuestionItem;
      expect(item.form.message, 'Open this');
      expect(item.form.fields, isEmpty);
    });
  });

  test('the card of an action in the running app has nothing else the agent sent', () {
    final item =
        ChatTranscript.fold(<SessionEvent>[
              _app(0, SessionEventKind.permissionRequest, const <String, Object?>{
                'requestId': 'r',
                'params': <String, Object?>{
                  'toolCall': <String, Object?>{
                    'toolCallId': 't',
                    'title': 'Look at the page',
                    'rawInput': <String, Object?>{'element': 'e1', 'command': 'only a preview'},
                    'content': <Object?>[
                      <String, Object?>{'type': 'diff', 'path': '/a.dart', 'newText': 'x'},
                    ],
                  },
                  'options': <Object?>[],
                  '_meta': <String, Object?>{
                    'flutter_code_agent': <String, Object?>{
                      'tool': 'tap',
                      'arguments': <String, Object?>{'element': 'e1'},
                      'target': 'Pay',
                    },
                  },
                },
              }),
            ]).single
            as PermissionItem;

    expect(item.title, 'tap "Pay"');
    expect(item.command, isNull);
    expect(item.diffs, isEmpty);
  });

  test('unanswered permission requests from an earlier run are stale', () {
    final request = SessionEvent(
      seq: 0,
      origin: SessionEventOrigin.agent,
      kind: SessionEventKind.permissionRequest,
      payload: const <String, Object?>{
        'requestId': 'claude#1#7',
        'params': <String, Object?>{
          'toolCall': <String, Object?>{
            'toolCallId': 't',
            'title': 'Run tests',
            'rawInput': <String, Object?>{'command': 'flutter test'},
          },
          'options': <Object?>[
            <String, Object?>{'optionId': 'allow', 'name': 'Allow', 'kind': 'allow_once'},
          ],
        },
      },
      createdAt: DateTime(2026),
    );

    final stale = ChatTranscript.fold(<SessionEvent>[request]).single as PermissionItem;
    final open =
        ChatTranscript.fold(
              <SessionEvent>[request],
              openPermissionIds: <String>{'claude#1#7'},
            ).single
            as PermissionItem;

    expect(stale.state, PermissionState.stale);
    expect(open.state, PermissionState.pending);
    expect(open.command, 'flutter test');
  });

  test('turn ends, system notes and unknown events', () {
    final items = ChatTranscript.fold(<SessionEvent>[
      _app(0, SessionEventKind.system, <String, Object?>{
        'type': 'turn_end',
        'stopReason': 'end_turn',
      }),
      _app(1, SessionEventKind.system, <String, Object?>{
        'type': 'turn_end',
        'stopReason': 'cancelled',
      }),
      _app(2, SessionEventKind.system, <String, Object?>{
        'type': 'error',
        'message': 'Agent stopped',
      }),
      _update(3, <String, Object?>{'sessionUpdate': 'usage_update', 'used': 1}),
      _update(4, <String, Object?>{'sessionUpdate': 'brand_new_update'}),
    ]);

    expect(items.map((i) => i.runtimeType), <Type>[TurnEndItem, SystemItem, UnknownItem]);
    expect((items[0] as TurnEndItem).stopReason, 'cancelled');
    expect((items[1] as SystemItem).message, 'Agent stopped');
    expect((items[2] as UnknownItem).kind, 'brand_new_update');
  });

  test('a turn end with usage is shown, with its tokens, even when it ended normally', () {
    final items = ChatTranscript.fold(<SessionEvent>[
      _app(0, SessionEventKind.system, <String, Object?>{
        'type': 'turn_end',
        'stopReason': 'end_turn',
        'usage': <String, Object?>{'inputTokens': 12, 'outputTokens': 3, 'totalTokens': 15},
      }),
      _app(1, SessionEventKind.system, <String, Object?>{
        'type': 'turn_end',
        'stopReason': 'end_turn',
        'usage': <String, Object?>{'inputTokens': 0, 'outputTokens': 0, 'totalTokens': 0},
      }),
    ]);

    expect(items.map((i) => i.runtimeType), <Type>[TurnEndItem]);
    final end = items.single as TurnEndItem;
    expect(end.stopReason, 'end_turn');
    expect(end.usage, const TurnUsage(input: 12, output: 3, total: 15));
  });

  test('a prompt keeps its text and attached files', () {
    final item =
        ChatTranscript.fold(<SessionEvent>[
              SessionEvent(
                seq: 0,
                origin: SessionEventOrigin.user,
                kind: SessionEventKind.prompt,
                payload: const <String, Object?>{
                  'sessionId': 's',
                  'prompt': <Object?>[
                    <String, Object?>{'type': 'text', 'text': 'Fix the bug in '},
                    <String, Object?>{
                      'type': 'resource_link',
                      'uri': 'file:///p/lib/main.dart',
                      'name': 'main.dart',
                    },
                  ],
                },
                createdAt: DateTime(2026),
              ),
            ]).single
            as UserMessageItem;

    expect(item.text, 'Fix the bug in ');
    expect(item.resources, <String>['file:///p/lib/main.dart']);
  });

  test('image blocks of a prompt become the images of the user message', () {
    final item =
        ChatTranscript.fold(<SessionEvent>[
              SessionEvent(
                seq: 0,
                origin: SessionEventOrigin.user,
                kind: SessionEventKind.prompt,
                payload: const <String, Object?>{
                  'sessionId': 's',
                  'prompt': <Object?>[
                    <String, Object?>{'type': 'text', 'text': 'What is wrong here?'},
                    <String, Object?>{'type': 'image', 'mimeType': 'image/png', 'data': 'AAAA'},
                    <String, Object?>{'type': 'image', 'mimeType': 'image/jpeg', 'data': 'BBBB'},
                    // Not an image the app can show.
                    <String, Object?>{'type': 'image', 'mimeType': 'image/png'},
                  ],
                },
                createdAt: DateTime(2026),
              ),
            ]).single
            as UserMessageItem;

    expect(item.text, 'What is wrong here?');
    expect(item.images, const <MessageImage>[
      MessageImage(mimeType: 'image/png', data: 'AAAA'),
      MessageImage(mimeType: 'image/jpeg', data: 'BBBB'),
    ]);
  });

  test('an image the journal keeps as a thumbnail is marked as one', () {
    final item =
        ChatTranscript.fold(<SessionEvent>[
              SessionEvent(
                seq: 0,
                origin: SessionEventOrigin.user,
                kind: SessionEventKind.prompt,
                payload: const <String, Object?>{
                  'sessionId': 's',
                  'prompt': <Object?>[
                    <String, Object?>{
                      'type': 'image',
                      'mimeType': 'image/png',
                      'data': 'AAAA',
                      '_meta': <String, Object?>{
                        'flutter_code_agent': <String, Object?>{'thumbnail': true},
                      },
                    },
                  ],
                },
                createdAt: DateTime(2026),
              ),
            ]).single
            as UserMessageItem;

    expect(item.text, isEmpty);
    expect(item.images, const <MessageImage>[
      MessageImage(mimeType: 'image/png', data: 'AAAA', isThumbnail: true),
    ]);
  });

  test('rules resource hidden from the user message', () {
    final item =
        ChatTranscript.fold(<SessionEvent>[
              SessionEvent(
                seq: 0,
                origin: SessionEventOrigin.user,
                kind: SessionEventKind.prompt,
                payload: <String, Object?>{
                  'sessionId': 's',
                  'prompt': <Object?>[
                    const <String, Object?>{'type': 'text', 'text': 'Fix the bug in '},
                    rulesResource('## base\nRule text'),
                    const <String, Object?>{
                      'type': 'resource_link',
                      'uri': 'file:///p/lib/main.dart',
                      'name': 'main.dart',
                    },
                  ],
                },
                createdAt: DateTime(2026),
              ),
            ]).single
            as UserMessageItem;

    expect(item.text, 'Fix the bug in ');
    expect(item.resources, <String>['file:///p/lib/main.dart']);
  });

  test('changed files of a turn become one item', () {
    final items = ChatTranscript.fold(<SessionEvent>[
      _app(0, SessionEventKind.turnFiles, <String, Object?>{
        'files': <Object?>[
          <String, Object?>{'path': 'lib/main.dart', 'status': ' M'},
          <String, Object?>{'path': 'README.md', 'status': '??'},
        ],
      }),
    ]);

    final files = (items.single as TurnFilesItem).files;
    expect(files.map((f) => f.path), <String>['lib/main.dart', 'README.md']);
  });

  test('the git root of a turn is kept; old journals have none', () {
    final items = ChatTranscript.fold(<SessionEvent>[
      _app(0, SessionEventKind.turnFiles, <String, Object?>{
        'root': '/repo',
        'files': <Object?>[
          <String, Object?>{'path': 'a.dart', 'status': ' M'},
        ],
      }),
      _app(1, SessionEventKind.turnFiles, <String, Object?>{
        'files': <Object?>[
          <String, Object?>{'path': 'b.dart', 'status': ' M'},
        ],
      }),
    ]);

    expect((items[0] as TurnFilesItem).root, '/repo');
    expect((items[1] as TurnFilesItem).root, isNull);
  });

  test('a turn can be restored only with both of its snapshots', () {
    List<bool> canRestore(Map<String, Object?> snapshots) => <bool>[
      for (final item in ChatTranscript.fold(<SessionEvent>[
        _app(0, SessionEventKind.turnFiles, <String, Object?>{
          'root': '/repo',
          'files': <Object?>[
            <String, Object?>{'path': 'a.dart', 'status': ' M'},
          ],
          ...snapshots,
        }),
      ]))
        (item as TurnFilesItem).canRestore,
    ];
    expect(canRestore(const <String, Object?>{'before': '1', 'after': '2'}), <bool>[true]);
    expect(canRestore(const <String, Object?>{'before': '1'}), <bool>[false]);
    // The turn of another chat, copied by a fork.
    expect(canRestore(const <String, Object?>{'before': '1', 'after': '2', 'copied': true}), <bool>[
      false,
    ]);
    expect(canRestore(const <String, Object?>{}), <bool>[false]);
  });

  test('restored files become one item with what happened to each', () {
    final item =
        ChatTranscript.fold(<SessionEvent>[
              _app(3, SessionEventKind.restoredFiles, <String, Object?>{
                'root': '/repo',
                'files': <Object?>[
                  <String, Object?>{'path': 'a', 'status': ' M', 'before': '2', 'after': '1'},
                  <String, Object?>{'path': 'b', 'status': 'clean', 'before': '2', 'after': null},
                  <String, Object?>{'path': 'c', 'status': 'clean', 'before': null, 'after': '1'},
                ],
                'failed': <Object?>[
                  <String, Object?>{'path': 'd', 'reason': 'There is a folder'},
                ],
              }),
            ]).single
            as RestoredFilesItem;
    expect(item.seq, 3);
    expect(item.root, '/repo');
    expect(
      <Object>[for (final f in item.files) (f.path, f.status, f.kind)],
      <Object>[
        ('a', ' M', RestoreKind.revert),
        ('b', 'clean', RestoreKind.delete),
        ('c', 'clean', RestoreKind.recreate),
      ],
    );
    expect(item.failed, <String, String>{'d': 'There is a folder'});
  });

  group('subagents', () {
    Map<String, Object?> call(String id, {String? parent, String kind = 'tool_call'}) =>
        <String, Object?>{
          'sessionUpdate': kind,
          'toolCallId': id,
          'title': id,
          if (parent != null)
            '_meta': <String, Object?>{
              'claudeCode': <String, Object?>{'parentToolUseId': parent},
            },
        };

    test('a restore copied by a fork cannot be undone there', () {
      bool canUndo(Map<String, Object?> payload) =>
          (ChatTranscript.fold(<SessionEvent>[
                    _app(0, SessionEventKind.restoredFiles, <String, Object?>{
                      'root': '/p',
                      ...payload,
                    }),
                  ]).single
                  as RestoredFilesItem)
              .canUndo;
      expect(canUndo(const <String, Object?>{}), isTrue);
      expect(canUndo(const <String, Object?>{'copied': true}), isFalse);
    });

    test('a call of a subagent knows the call that started it', () {
      final items = ChatTranscript.fold(<SessionEvent>[
        _update(0, call('agent')),
        _update(1, call('read', parent: 'agent')),
        _update(2, <String, Object?>{
          'sessionUpdate': 'tool_call_update',
          'toolCallId': 'read',
          'status': 'completed',
        }),
      ]).cast<ToolCallItem>();

      expect(items.map((item) => item.parentToolCallId), <String?>[null, 'agent']);
      expect(items.last.status, 'completed');
    });

    test('an update can bring the parent later', () {
      final items = ChatTranscript.fold(<SessionEvent>[
        _update(0, call('agent')),
        _update(1, call('read')),
        _update(2, call('read', parent: 'agent', kind: 'tool_call_update')),
      ]).cast<ToolCallItem>();

      expect(items.last.parentToolCallId, 'agent');
    });

    test('a message goes on around the calls of a subagent in the background', () {
      final items = ChatTranscript.fold(<SessionEvent>[
        _update(0, call('agent')),
        _update(1, _chunk('One ', id: 'm')),
        _update(2, call('read', parent: 'agent')),
        _update(3, _chunk('message.', id: 'm')),
      ]);

      expect(items, hasLength(3));
      expect((items[1] as AgentMessageItem).text, 'One message.');
    });

    test('a thought goes on around them too, and keeps its time', () {
      final items = ChatTranscript.fold(<SessionEvent>[
        _update(0, call('agent')),
        _update(1, _chunk('One ', id: 'm', thought: true)),
        _update(2, call('read', parent: 'agent')),
        _update(3, _chunk('thought.', id: 'm', thought: true)),
      ]);

      expect((items[1] as AgentThoughtItem).text, 'One thought.');
      expect((items[1] as AgentThoughtItem).duration, Duration.zero);
    });

    test('a call of the agent itself still ends the message', () {
      final items = ChatTranscript.fold(<SessionEvent>[
        _update(0, _chunk('Before.', id: 'm')),
        _update(1, call('read')),
        _update(2, _chunk('After.', id: 'm')),
      ]);

      expect(items, hasLength(3));
    });
  });
}
