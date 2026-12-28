import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_agent_binary.dart';

Future<void> _until<T>(ValueListenable<T> notifier, bool Function(T value) test) {
  if (test(notifier.value)) return Future<void>.value();
  final done = Completer<void>();
  void listener() {
    if (test(notifier.value) && !done.isCompleted) done.complete();
  }

  notifier.addListener(listener);
  return done.future
      .timeout(const Duration(seconds: 15))
      .whenComplete(() => notifier.removeListener(listener));
}

List<Object?> _answers(LiveSession live) => <Object?>[
  for (final event in live.store.events)
    if (event.kind == 'agent_message_chunk')
      if (event.payload case {'params': {'update': {'content': {'text': final String text}}}})
        jsonDecode(text),
];

List<SessionEvent> _events(LiveSession live, String kind) =>
    live.store.events.where((e) => e.kind == kind).toList();

void main() {
  late Directory temp;
  late AgentDefinition fakeAgent;
  late ShellEnvironment environment;
  late AppDatabase database;
  late AgentHub hub;
  late int chat;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('agent_hub_question_test');
    fakeAgent = await compileFakeAgent(temp);
    environment = await ShellEnvironment.resolve();
  });

  tearDownAll(() => temp.deleteSync(recursive: true));

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    final projectId = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: temp.path, name: 'project'));
    chat = await database
        .into(database.sessionsTable)
        .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'fake'));
    hub = AgentHub(
      database: database,
      environment: environment,
      agents: <String, AgentDefinition>{'fake': fakeAgent},
      connector: (definition, onPermission) => AgentConnection.start(
        definition: definition,
        environment: environment,
        onPermissionRequest: onPermission,
        initializeTimeout: const Duration(seconds: 20),
      ),
      cancelTimeout: const Duration(seconds: 1),
    );
  });

  tearDown(() async {
    await hub.dispose();
    await database.close();
  });

  Future<String> asked(LiveSession live) async {
    await _until(live.status, (s) => s == SessionStatus.awaitingPermission);
    return _events(live, SessionEventKind.questionRequest).last.payload['requestId']! as String;
  }

  test(
    'a question waits for the user, is journaled raw, and its answer goes to the agent',
    () async {
      final live = await hub.session(chat);
      final changes = <String>[];
      final subscription = hub.statusChanges.listen(
        (change) =>
            changes.add('${change.sessionId == chat}:${change.from.name}>${change.to.name}'),
      );
      addTearDown(subscription.cancel);

      final turn = hub.prompt(chat, 'question one');
      final requestId = await asked(live);
      expect(
        _events(live, SessionEventKind.questionRequest).single.payload['params'],
        containsPair('message', 'How should the cart be stored?'),
      );
      expect(hub.permissions.pendingFor(chat), <String>[requestId]);
      expect(hub.answerQuestion(chat + 1, requestId, const <String, Object?>{}), isFalse);

      const content = <String, Object?>{
        'question_0': 'drift',
        'question_0_custom': 'keep it small',
      };
      expect(hub.answerQuestion(chat, requestId, content), isTrue);
      await turn;

      expect(live.status.value, SessionStatus.idle);
      expect(_answers(live), <Object?>[
        <String, Object?>{'action': 'accept', 'content': content},
      ]);
      expect(_events(live, SessionEventKind.questionResolution).single.payload, <String, Object?>{
        'requestId': requestId,
        'outcome': 'answered',
        'content': content,
      });
      expect(
        changes,
        containsAllInOrder(<String>[
          'true:running>awaitingPermission',
          'true:awaitingPermission>running',
          'true:running>idle',
        ]),
      );
    },
  );

  test('a skipped question is declined and the turn goes on', () async {
    final live = await hub.session(chat);
    final turn = hub.prompt(chat, 'question one');
    expect(hub.skipQuestion(chat, await asked(live)), isTrue);
    await turn;

    expect(_answers(live), <Object?>[
      <String, Object?>{'action': 'decline'},
    ]);
    expect(
      _events(live, SessionEventKind.questionResolution).single.payload,
      containsPair('outcome', 'skipped'),
    );
  });

  test('stop cancels the question', () async {
    final live = await hub.session(chat);
    final turn = hub.prompt(chat, 'question one');
    await asked(live);
    await hub.cancel(chat);
    await turn;

    expect(_answers(live), <Object?>[
      <String, Object?>{'action': 'cancel'},
    ]);
    expect(
      _events(live, SessionEventKind.questionResolution).single.payload,
      containsPair('outcome', 'cancelled'),
    );
  });

  test('a form the app cannot show is declined at once and said so', () async {
    final live = await hub.session(chat);
    await hub.prompt(chat, 'question odd');
    await hub.prompt(chat, 'question url');

    expect(_answers(live), <Object?>[
      <String, Object?>{'action': 'decline'},
      <String, Object?>{'action': 'decline'},
    ]);
    expect(
      _events(live, SessionEventKind.questionResolution).map((e) => e.payload['outcome']),
      <String>['unsupported', 'unsupported'],
    );
  });

  test('a question the agent takes back is closed and the turn goes on', () async {
    final live = await hub.session(chat);
    final turn = hub.prompt(chat, 'question withdrawn');
    final requestId = await asked(live);
    await _until(live.status, (s) => s != SessionStatus.awaitingPermission);

    expect(hub.answerQuestion(chat, requestId, const <String, Object?>{}), isFalse);
    // The fake agent cannot know when the app let go: only the journal is checked.
    await turn.catchError((Object _) {});
    expect(
      _events(live, SessionEventKind.questionResolution).single.payload,
      containsPair('outcome', 'cancelled'),
    );
  });

  test('the status waits until both open questions are answered', () async {
    final live = await hub.session(chat);
    final turn = hub.prompt(chat, 'question twice');
    await asked(live);
    while (hub.permissions.pendingFor(chat).length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final [first, second] = hub.permissions.pendingFor(chat);
    hub.answerQuestion(chat, first, const <String, Object?>{'question_0': 'drift'});
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(live.status.value, SessionStatus.awaitingPermission);
    hub.skipQuestion(chat, second);
    await turn;
    expect(live.status.value, SessionStatus.idle);
  });

  test('a secret answer goes to the agent and not to the journal', () async {
    final live = await hub.session(chat);
    final turn = hub.prompt(chat, 'question secret');
    hub.answerQuestion(chat, await asked(live), const <String, Object?>{'token': 'test-value'});
    await turn;

    expect(_answers(live), <Object?>[
      <String, Object?>{
        'action': 'accept',
        'content': <String, Object?>{'token': 'test-value'},
      },
    ]);
    expect(
      _events(live, SessionEventKind.questionResolution).single.payload['content'],
      <String, Object?>{'token': '•••'},
    );
  });
}
