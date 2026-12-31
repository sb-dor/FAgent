import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_acp_sdk/dart_acp_sdk.dart' as acp;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/session_context.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/chat/controller/chat_queue_controller.dart';
import 'package:flutter_code_agent/sessions/data/sessions_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_agent_binary.dart';

/// Completes when [notifier] reaches a value matching [test].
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

/// Waits until the prompt of the current turn is journaled and sent (`running`
/// is set earlier, when the turn is reserved).
Future<void> _eventually(Future<bool> Function() test) async {
  for (var i = 0; i < 500; i++) {
    if (await test()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('It did not happen within five seconds');
}

Future<void> _untilSent(LiveSession live) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (!live.store.events.any((e) => e.kind == SessionEventKind.prompt)) {
    if (DateTime.now().isAfter(deadline)) throw TimeoutException('prompt was not sent');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  await Future<void>.delayed(const Duration(milliseconds: 100));
}

List<String> _agentText(LiveSession live) => <String>[
  for (final event in live.store.events)
    if (event.kind == 'agent_message_chunk')
      if (event.payload case {'params': {'update': {'content': {'text': final String text}}}}) text,
];

void main() {
  late Directory temp;
  late AgentDefinition fakeAgent;
  late ShellEnvironment environment;
  late AppDatabase database;
  late int projectId;
  final hubs = <AgentHub>[];

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('agent_hub_test');
    fakeAgent = await compileFakeAgent(
      temp,
      environment: <String, String>{'FAKE_AGENT_PID_FILE': '${temp.path}/spawned.pid'},
    );
    environment = await ShellEnvironment.resolve();
  });

  tearDownAll(() => temp.deleteSync(recursive: true));

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    projectId = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: temp.path, name: 'project'));
  });

  tearDown(() async {
    for (final hub in hubs) {
      await hub.dispose();
    }
    hubs.clear();
    await database.close();
  });

  AgentHub newHub({
    List<TurnObserver> observers = const <TurnObserver>[],
    Future<Map<String, String>> Function(String agentId)? sessionDefaults,
    Duration setupTimeout = const Duration(seconds: 60),
    void Function(String agentId, List<Map<String, Object?>> options)? onConfigOptions,
    SessionContextProvider? sessionContext,
    AgentDefinition? agent,
  }) {
    final hub = AgentHub(
      sessionContext: sessionContext,
      observers: observers,
      sessionDefaults: sessionDefaults,
      onConfigOptions: onConfigOptions,
      setupTimeout: setupTimeout,
      database: database,
      environment: environment,
      agents: <String, AgentDefinition>{'fake': agent ?? fakeAgent},
      connector: (definition, onPermission) => AgentConnection.start(
        definition: definition,
        environment: environment,
        onPermissionRequest: onPermission,
        initializeTimeout: const Duration(seconds: 20),
      ),
      cancelTimeout: const Duration(seconds: 1),
    );
    hubs.add(hub);
    return hub;
  }

  Future<int> newChat({String? acpSessionId}) => database
      .into(database.sessionsTable)
      .insert(
        SessionsTableCompanion.insert(
          projectId: projectId,
          agentId: 'fake',
          acpSessionId: acpSessionId == null
              ? const Value<String?>.absent()
              : Value<String?>(acpSessionId),
        ),
      );

  test('the turn end keeps the usage the agent reported for the turn', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);

    await hub.prompt(chat, 'usage 1200 340');

    expect(live.store.events.last.payload, <String, Object?>{
      'type': 'turn_end',
      'stopReason': 'end_turn',
      'usage': <String, Object?>{
        'inputTokens': 1200,
        'outputTokens': 340,
        'cachedReadTokens': 0,
        'totalTokens': 1540,
      },
    });
  });

  test('a turn without usage journals the stop reason only', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);

    await hub.prompt(chat, 'echo hi');

    expect(live.store.events.last.payload, <String, Object?>{
      'type': 'turn_end',
      'stopReason': 'end_turn',
    });
  });

  test('the agent names the chat, until the user does', () async {
    final hub = newHub();
    final chat = await newChat();
    Future<String> title() async => (await (database.select(
      database.sessionsTable,
    )..where((s) => s.id.equals(chat))).getSingle()).title;

    await hub.prompt(chat, 'echo hello');
    expect(await title(), 'echo hello');
    await hub.prompt(chat, 'title Greeting');
    await _eventually(() async => await title() == 'Greeting');
    await hub.prompt(chat, 'title ${'long ' * 30}');
    await _eventually(() async => await title() == ('long ' * 12).trim());
    await hub.prompt(chat, 'title  ');
    await hub.prompt(chat, 'title Again');
    await _eventually(() async => await title() == 'Again');

    await (database.update(database.sessionsTable)..where((s) => s.id.equals(chat))).write(
      const SessionsTableCompanion(title: Value<String>('Mine')),
    );
    await hub.prompt(chat, 'title Not this');
    await pumpEventQueue(times: 200);
    expect(await title(), 'Mine');
  });

  test('a name of the user stays, also one the agent gave before or gives later', () async {
    final hub = newHub();
    final sessions = SessionsRepositoryImpl(
      database: database,
      hub: hub,
      queuedChats: ChatQueueRegistry(create: (_) => throw UnimplementedError()),
    );
    Future<String> titleOf(int chat) async => (await (database.select(
      database.sessionsTable,
    )..where((s) => s.id.equals(chat))).getSingle()).title;

    final back = await newChat();
    await hub.prompt(back, 'title A');
    await hub.prompt(back, 'title B');
    await _eventually(() async => await titleOf(back) == 'B');
    await sessions.rename(back, 'A');
    await hub.prompt(back, 'title C');
    await pumpEventQueue(times: 200);
    expect(await titleOf(back), 'A');

    final same = await newChat();
    await hub.prompt(same, 'echo hello');
    await sessions.rename(same, 'Same');
    await hub.prompt(same, 'title Same');
    await hub.prompt(same, 'title Other');
    await pumpEventQueue(times: 200);
    expect(await titleOf(same), 'Same');
  });

  test('a message that waits to be repeated still does when the agent does not start', () async {
    final hub = AgentHub(
      database: database,
      environment: environment,
      agents: <String, AgentDefinition>{'fake': fakeAgent},
      connector: (_, _) => Future<AgentConnection>.error(const AgentStartException('no network')),
    );
    hubs.add(hub);
    final chat = await newChat();
    final live = await hub.session(chat);
    live
      ..lastPrompt = <Map<String, Object?>>[
        <String, Object?>{'type': 'text', 'text': 'hello'},
      ]
      ..canRetryPrompt.value = true;

    await expectLater(hub.retryPrompt(chat), throwsA(isA<AgentStartException>()));

    expect(live.canRetryPrompt.value, isTrue);
    expect(live.lastPrompt!.single['text'], 'hello');
  });

  test('the chat title is cut by characters, never inside an emoji', () async {
    final hub = newHub();
    final chat = await newChat();
    final prompt = '${'a' * 59}👍🏽 and more text after it';

    await hub.prompt(chat, prompt);

    final record = await (database.select(
      database.sessionsTable,
    )..where((s) => s.id.equals(chat))).getSingle();
    expect(record.title, '${'a' * 59}👍🏽');
    expect(record.title.characters.length, 60);
    expect(utf8.decode(utf8.encode(record.title)), record.title);
    expect(record.title, isNot(contains('\u{FFFD}')));
  });

  test('the first prompt creates the agent session and journals the turn', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    final statuses = <SessionStatus>[];
    live.status.addListener(() => statuses.add(live.status.value));

    await hub.prompt(chat, 'echo hello world');

    expect(statuses, <SessionStatus>[
      SessionStatus.starting,
      SessionStatus.creating,
      SessionStatus.idle,
      SessionStatus.running,
      SessionStatus.idle,
    ]);
    final record = await (database.select(
      database.sessionsTable,
    )..where((s) => s.id.equals(chat))).getSingle();
    expect(record.acpSessionId, live.acpSessionId);
    expect(record.title, 'echo hello world');
    expect(live.store.events.first.kind, SessionEventKind.prompt);
    expect(_agentText(live).join(), 'hello world');
    expect(live.store.events.last.payload, containsPair('stopReason', 'end_turn'));
  });

  test('an embedded resource block reaches the agent intact and is journaled', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    const skill = <String, Object?>{
      'type': 'resource',
      'resource': <String, Object?>{
        'uri': 'skill://feature-architecture/SKILL.md',
        'mimeType': 'text/markdown',
        'text': '# Feature architecture\n',
      },
    };

    await hub.prompt(chat, 'echo hello', resources: <Map<String, Object?>>[skill]);

    final prompt = live.store.events.firstWhere((e) => e.kind == SessionEventKind.prompt);
    expect(prompt.payload['prompt'], <Object?>[
      <String, Object?>{'type': 'text', 'text': 'echo hello'},
      skill,
    ]);
    expect(_agentText(live).join(), 'hello');
  });

  test('config options reach onConfigOptions', () async {
    final reported = <(String, List<Map<String, Object?>>)>[];
    final hub = newHub(onConfigOptions: (agentId, options) => reported.add((agentId, options)));
    final chat = await newChat();
    await hub.session(chat);
    expect(reported, isEmpty);

    await hub.prompt(chat, 'echo hi');

    expect(reported, isNotEmpty);
    expect(reported.every((r) => r.$1 == 'fake' && r.$2.isNotEmpty), isTrue);
    expect(reported.last.$2.any((o) => o['id'] == 'mode'), isTrue);
  });

  test('a failing onConfigOptions does not break the chat', () async {
    final hub = newHub(onConfigOptions: (_, _) => throw StateError('catalog is gone'));
    final chat = await newChat();

    await hub.prompt(chat, 'echo hi');

    expect(_agentText(await hub.session(chat)).join(), 'hi');
  });

  String? modeOf(LiveSession live) => [
    for (final o in live.configOptions.value)
      if (o['id'] == 'mode') o['currentValue'] as String?,
  ].firstOrNull;

  test('a new chat starts in the default mode', () async {
    final hub = newHub(sessionDefaults: (_) async => <String, String>{'mode': 'acceptEdits'});
    final chat = await newChat();
    final live = await hub.session(chat);

    await hub.prompt(chat, 'echo hi');

    expect(modeOf(live), 'acceptEdits');
    expect(_agentText(live).join(), 'hi');
  });

  test('a bypass or unknown default is ignored', () async {
    for (final defaults in <Map<String, String>>[
      <String, String>{'mode': 'bypassPermissions'},
      <String, String>{'mode': 'nope', 'model': 'x'},
    ]) {
      final hub = newHub(sessionDefaults: (_) async => defaults);
      final chat = await newChat();
      final live = await hub.session(chat);

      await hub.prompt(chat, 'echo hi');

      expect(modeOf(live), 'default');
      expect(_agentText(live).join(), 'hi');
    }
  });

  test('a failing defaults source does not block the chat', () async {
    final hub = newHub(sessionDefaults: (_) async => throw StateError('no settings'));
    final chat = await newChat();
    final live = await hub.session(chat);

    await hub.prompt(chat, 'echo hi');

    expect(modeOf(live), 'default');
    expect(_agentText(live).join(), 'hi');
  });

  String? optionOf(LiveSession live, String id) => [
    for (final o in live.configOptions.value)
      if (o['id'] == id) o['currentValue'] as String?,
  ].firstOrNull;

  test('a failing default is skipped and the others still apply', () async {
    final hub = newHub(
      sessionDefaults: (_) async => <String, String>{'model': 'bad', 'mode': 'acceptEdits'},
    );
    final chat = await newChat();
    final live = await hub.session(chat);

    await hub.prompt(chat, 'echo hi');

    expect(optionOf(live, 'model'), 'm1');
    expect(modeOf(live), 'acceptEdits');
    expect(_agentText(live).join(), 'hi');
  });

  test('several defaults apply in order and each response replaces the options', () async {
    final hub = newHub(
      sessionDefaults: (_) async => <String, String>{
        'effort': 'high',
        'model': 'm2',
        'mode': 'acceptEdits',
      },
    );
    final chat = await newChat();
    final live = await hub.session(chat);
    final seen = <List<String?>>[];
    live.configOptions.addListener(
      () => seen.add(<String?>[
        optionOf(live, 'effort'),
        optionOf(live, 'model'),
        optionOf(live, 'mode'),
      ]),
    );

    await hub.prompt(chat, 'echo hi');

    expect(seen, <List<String?>>[
      <String?>['low', 'm1', 'default'],
      <String?>['high', 'm1', 'default'],
      <String?>['high', 'm2', 'default'],
      <String?>['high', 'm2', 'acceptEdits'],
    ]);
  });

  test('a default the agent never answers stops the rest and the chat still starts', () async {
    final hub = newHub(
      setupTimeout: const Duration(milliseconds: 800),
      sessionDefaults: (_) async => <String, String>{'model': 'slow', 'mode': 'acceptEdits'},
    );
    final chat = await newChat();
    final live = await hub.session(chat);

    await hub.prompt(chat, 'echo hi');

    expect(optionOf(live, 'model'), 'm1');
    expect(modeOf(live), 'default');
    expect(_agentText(live).join(), 'hi');
  });

  test('notifications sent while the defaults are applied reach the chat', () async {
    final hub = newHub(sessionDefaults: (_) async => <String, String>{'model': 'cmd'});
    final chat = await newChat();
    final live = await hub.session(chat);

    await hub.prompt(chat, 'echo hi');

    expect(optionOf(live, 'model'), 'cmd');
    expect(live.availableCommands.value.map((c) => c['name']), contains('late'));
  });

  test('a new agent session after a failed load gets the defaults too', () async {
    final hub = newHub(sessionDefaults: (_) async => <String, String>{'mode': 'acceptEdits'});
    final chat = await newChat(acpSessionId: 'missing');
    final live = await hub.session(chat);
    await expectLater(hub.prompt(chat, 'echo x'), throwsA(isA<Object>()));

    await hub.startNewAgentSession(chat);

    expect(live.status.value, SessionStatus.idle);
    expect(modeOf(live), 'acceptEdits');
  });

  test('a config option change returns the agent\'s new options', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    await hub.prompt(chat, 'echo hi');
    expect(modeOf(live), 'default');

    await hub.setConfigOption(chat, 'mode', 'acceptEdits');

    expect(modeOf(live), 'acceptEdits');
    expect(live.bypassAcknowledged.value, isFalse);
    await hub.acknowledgeBypass(chat);
    expect(live.bypassAcknowledged.value, isTrue);
  });

  test('a session in bypass mode holds the prompt until the user allows it', () async {
    final hub = newHub();
    final chat = await newChat(acpSessionId: 'bypass-1');
    final live = await hub.session(chat);

    await expectLater(hub.prompt(chat, 'echo hi'), throwsA(isA<BypassNotAllowedException>()));

    expect(live.status.value, SessionStatus.idle);
    expect(live.bypassBlocked, isTrue);
    expect(live.canRetryPrompt.value, isTrue);
    expect(live.store.events.where((e) => e.kind == SessionEventKind.prompt), isEmpty);
    await hub.acknowledgeBypass(chat);
    await hub.retryPrompt(chat);
    expect(_agentText(live).join(), 'hi');
  });

  test('a prompt while one is held for bypass is refused and keeps the held one', () async {
    final hub = newHub();
    final chat = await newChat(acpSessionId: 'bypass-held');
    final live = await hub.session(chat);
    await expectLater(hub.prompt(chat, 'echo first'), throwsA(isA<BypassNotAllowedException>()));

    await expectLater(hub.prompt(chat, 'echo second'), throwsA(isA<BypassNotAllowedException>()));

    expect(live.canRetryPrompt.value, isTrue);
    await hub.acknowledgeBypass(chat);
    await hub.retryPrompt(chat);
    expect(_agentText(live).join(), 'first');
  });

  test('bypass consent is stored with the chat and survives a restart', () async {
    final chat = await newChat(acpSessionId: 'bypass-2');
    await newHub().acknowledgeBypass(chat);
    final record = await (database.select(
      database.sessionsTable,
    )..where((s) => s.id.equals(chat))).getSingle();
    expect(record.bypassAllowedAt, isNotNull);

    final restarted = newHub();
    final live = await restarted.session(chat);
    await restarted.prompt(chat, 'echo hi');
    expect(_agentText(live).join(), 'hi');
  });

  test('choosing bypass as the mode allows it for the chat', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    await hub.prompt(chat, 'echo hi');

    await hub.setConfigOption(chat, 'mode', 'bypassPermissions');

    expect(live.bypassAcknowledged.value, isTrue);
    expect(live.bypassBlocked, isFalse);
    await hub.prompt(chat, 'echo again');
    expect(_agentText(live).join(), 'hiagain');
  });

  test('permission requests wait for the user and are journaled', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);

    final turn = hub.prompt(chat, 'permission');
    await _until(live.status, (s) => s == SessionStatus.awaitingPermission);
    final request = live.store.events.singleWhere(
      (e) => e.kind == SessionEventKind.permissionRequest,
    );
    expect(hub.resolvePermission(chat, request.payload['requestId']! as String, 'allow'), isTrue);
    await turn;

    expect(live.status.value, SessionStatus.idle);
    expect(
      live.store.events.singleWhere((e) => e.kind == SessionEventKind.permissionResolution).payload,
      containsPair('optionId', 'allow'),
    );
    expect(_agentText(live), <String>['allow']);
    // The raw request frame is not journaled twice.
    expect(live.store.events.where((e) => e.kind == 'session/request_permission'), isEmpty);
  });

  test('several permission requests in one turn are answered one by one', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    List<String> requests() => <String>[
      for (final e in live.store.events)
        if (e.kind == SessionEventKind.permissionRequest) e.payload['requestId']! as String,
    ];

    final turn = hub.prompt(chat, 'permission 2');
    await _until(live.status, (s) => s == SessionStatus.awaitingPermission);
    expect(hub.resolvePermission(chat, requests().single, 'allow'), isTrue);
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (requests().length < 2) {
      if (DateTime.now().isAfter(deadline)) fail('the second request never came');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(requests().toSet(), hasLength(2), reason: 'each request has its own id');
    expect(hub.resolvePermission(chat, requests().first, 'reject'), isFalse, reason: 'answered');
    expect(hub.resolvePermission(chat, requests().last, 'reject'), isTrue);
    await turn;

    expect(_agentText(live), <String>['allow', 'reject']);
    expect(
      live.store.events.where((e) => e.kind == SessionEventKind.permissionResolution),
      hasLength(2),
    );
  });

  test('a prompt whose journal write fails is not sent', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    await hub.prompt(chat, 'echo one');
    await live.store.flush();

    await database.customStatement('DROP TABLE session_events');
    await hub.prompt(chat, 'echo two');
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(live.status.value, SessionStatus.error);
    expect(_agentText(live).join(), 'one', reason: 'the agent never got the second prompt');
  });

  test('stop ends a long turn without waiting for the setup lane', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);

    final turn = hub.prompt(chat, 'hang');
    await _untilSent(live);
    await hub.cancel(chat);
    expect(live.status.value, SessionStatus.cancelling);
    await turn;

    expect(live.status.value, SessionStatus.idle);
    expect(live.store.events.last.payload, containsPair('stopReason', 'cancelled'));
  });

  test('stop while waiting for permission declines the request', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);

    final turn = hub.prompt(chat, 'permission');
    await _until(live.status, (s) => s == SessionStatus.awaitingPermission);
    await hub.cancel(chat);
    await turn;

    expect(
      live.store.events.singleWhere((e) => e.kind == SessionEventKind.permissionResolution).payload,
      containsPair('outcome', 'cancelled'),
    );
    expect(_agentText(live), <String>['cancelled']);
  });

  test('a restarted app loads the agent session without journaling the replay', () async {
    final chat = await newChat();
    final first = newHub();
    await first.prompt(chat, 'echo one');
    final journal = (await first.session(chat)).store.events.length;
    await first.dispose();

    final second = newHub();
    final live = await second.session(chat);
    expect(live.store.events, hasLength(journal));
    final statuses = <SessionStatus>[];
    live.status.addListener(() => statuses.add(live.status.value));

    await second.prompt(chat, 'echo two');

    expect(statuses.take(3), <SessionStatus>[
      SessionStatus.starting,
      SessionStatus.loading,
      SessionStatus.idle,
    ]);
    expect(_agentText(live), isNot(contains('earlier answer')));
    expect(_agentText(live).join(), 'onetwo');
  });

  test('a new chat whose agent could not start can still change its agent', () async {
    final hub = newHub(
      agent: AgentDefinition(
        id: 'fake',
        displayName: 'Broken',
        executable: '${temp.path}/no-such-agent',
      ),
    );
    final chat = await newChat();
    final live = await hub.session(chat);

    await expectLater(hub.prompt(chat, 'echo x'), throwsA(anything));

    expect(live.status.value, SessionStatus.error);
    expect(live.acpSessionId, isNull);
    expect(hub.canChangeAgent(chat), isTrue);
    expect(await hub.forget(chat), isTrue);
    expect(hub.opened(chat), isNull);
  });

  test('loading an unknown agent session fails with notFound and can start over', () async {
    final hub = newHub();
    final chat = await newChat(acpSessionId: 'missing');
    final live = await hub.session(chat);

    await expectLater(hub.prompt(chat, 'echo x'), throwsA(isA<Object>()));
    expect(live.status.value, SessionStatus.setupFailed);
    expect(live.problem.value?.kind, SessionProblemKind.notFound);
    expect(live.interrupted, SessionOperation.load);

    await hub.startNewAgentSession(chat);

    expect(live.status.value, SessionStatus.idle);
    expect(live.acpSessionId, isNot('missing'));
    expect(live.store.events.last.payload, containsPair('type', 'context_lost'));
    await hub.prompt(chat, 'echo again');
    expect(_agentText(live).join(), 'again');
  });

  test('authRequired on a prompt moves the chat to needsAuth', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);

    await hub.prompt(chat, 'auth');

    expect(live.status.value, SessionStatus.needsAuth);
    expect(live.problem.value?.kind, SessionProblemKind.auth);
    expect(live.interrupted, SessionOperation.prompt);
  });

  test('a login restarts the agent and offers to repeat the prompt', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    await hub.prompt(chat, 'auth');
    expect(live.status.value, SessionStatus.needsAuth);

    final login = await hub.login('fake', 'claude-ai-login');
    expect(await hub.login('fake', 'claude-ai-login'), same(login), reason: 'one login per agent');
    expect(await login.succeeded, isTrue);
    expect(login.output.value, contains('Logged in (--claudeai)'));
    await _until(live.status, (s) => s == SessionStatus.cold);

    expect(live.canRetryPrompt.value, isTrue);
    await hub.prompt(chat, 'echo after login');
    expect(_agentText(live).join(), 'after login');
  });

  test('a login continues every chat of the agent that waits for it', () async {
    final hub = newHub();
    final first = await newChat();
    final second = await newChat();
    final lives = <LiveSession>[await hub.session(first), await hub.session(second)];
    await hub.prompt(first, 'auth');
    await hub.prompt(second, 'auth');
    expect(lives.map((l) => l.status.value), everyElement(SessionStatus.needsAuth));

    expect(await (await hub.login('fake', 'claude-ai-login')).succeeded, isTrue);
    for (final live in lives) {
      await _until(live.status, (s) => s == SessionStatus.cold);
      expect(live.canRetryPrompt.value, isTrue);
    }

    await hub.retryPrompt(first);
    await hub.prompt(second, 'echo second');
    expect(_agentText(lives.last).join(), 'second');
  });

  test('agent output before a crash is saved', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);

    await hub.prompt(chat, 'say-crash last words');
    await _until(live.status, (s) => s == SessionStatus.error);

    final rows = await (database.select(
      database.sessionEventsTable,
    )..where((e) => e.sessionId.equals(chat))).get();
    expect(rows.map((r) => r.kind), contains('agent_message_chunk'));
  });

  test('a line that is not JSON from the agent does not hang the chat', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);

    await hub.prompt(chat, 'garbage').timeout(const Duration(seconds: 15));

    expect(live.status.value, isIn(<SessionStatus>[SessionStatus.idle, SessionStatus.error]));
    if (live.status.value == SessionStatus.error) expect(live.problem.value, isNotNull);
    await hub.prompt(chat, 'echo still works');
    expect(_agentText(live).join(), endsWith('still works'));
  });

  test('an agent crash moves the busy chat to error and the next prompt restarts it', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);

    await hub.prompt(chat, 'crash');
    await _until(live.status, (s) => s == SessionStatus.error);
    expect(
      live.problem.value?.kind,
      isIn(<SessionProblemKind>[SessionProblemKind.crash, SessionProblemKind.transient]),
    );

    await hub.prompt(chat, 'echo back');
    expect(live.status.value, SessionStatus.idle);
    expect(_agentText(live).join(), 'back');
  });

  test('a turn that failed because of a limit says when it ends', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    // Whole seconds, as the agent reports it.
    final end = DateTime.fromMillisecondsSinceEpoch(
      (DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600) * 1000,
    );

    await hub.prompt(chat, 'limit ${end.millisecondsSinceEpoch ~/ 1000}');
    expect(live.status.value, SessionStatus.error);
    expect(live.problem.value?.kind, SessionProblemKind.transient);
    expect(live.problem.value?.limitEndsAt, end);

    // Without a report the text says it.
    final other = await newChat();
    final otherLive = await hub.session(other);
    await hub.prompt(other, 'limit text');
    expect(otherLive.problem.value?.limitEndsAt?.hour, 5);

    // The next turn is not about the limit.
    await hub.prompt(chat, 'echo back');
    expect(live.status.value, SessionStatus.idle);
    expect(live.problem.value, isNull);
  });

  test('a prompt during a running turn is rejected', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);

    final turn = hub.prompt(chat, 'hang');
    await _until(live.status, (s) => s == SessionStatus.running);
    await expectLater(hub.prompt(chat, 'echo no'), throwsStateError);
    await hub.cancel(chat);
    await turn;
  });

  test('dispose cancels running turns and stops the agent', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);

    final turn = hub.prompt(chat, 'hang');
    await _until(live.status, (s) => s == SessionStatus.running);
    await hub.dispose();
    await turn.timeout(const Duration(seconds: 5));

    expect(live.status.value, SessionStatus.disposed);
    expect(live.store.isClosed, isTrue);
  });

  test('two chats share one agent process', () async {
    final hub = newHub();
    final a = await newChat();
    final b = await newChat();

    await Future.wait(<Future<void>>[hub.prompt(a, 'echo aa'), hub.prompt(b, 'echo bb')]);

    final liveA = await hub.session(a);
    final liveB = await hub.session(b);
    expect(_agentText(liveA).join(), 'aa');
    expect(_agentText(liveB).join(), 'bb');
    expect(liveA.acpSessionId, isNot(liveB.acpSessionId));
  });

  group('review regressions', () {
    test('two prompts at once in one chat send only one', () async {
      final hub = newHub();
      final chat = await newChat();
      final live = await hub.session(chat);

      final results = await Future.wait(<Future<Object?>>[
        hub.prompt(chat, 'echo first').then<Object?>((_) => null, onError: (Object e) => e),
        hub.prompt(chat, 'echo second').then<Object?>((_) => null, onError: (Object e) => e),
      ]);

      expect(results.whereType<StateError>(), hasLength(1));
      expect(live.store.events.where((e) => e.kind == SessionEventKind.prompt), hasLength(1));
      expect(live.status.value, SessionStatus.idle);
    });

    test('stop during turn preparation sends nothing and returns to idle', () async {
      final gate = Completer<void>();
      final hub = newHub(observers: <TurnObserver>[_GateObserver(gate.future)]);
      final chat = await newChat();
      final live = await hub.session(chat);

      final turn = hub.prompt(chat, 'echo never');
      await _until(live.status, (s) => s == SessionStatus.running);
      await hub.cancel(chat);
      gate.complete();
      await turn;

      expect(live.status.value, SessionStatus.idle);
      expect(live.store.events.where((e) => e.kind == SessionEventKind.prompt), isEmpty);
    });

    test(
      'an agent that stops while the turn is prepared ends it without a null check error',
      () async {
        final gate = Completer<void>();
        final hub = newHub(observers: <TurnObserver>[_GateObserver(gate.future)]);
        final chat = await newChat();
        final live = await hub.session(chat);

        final turn = hub.prompt(chat, 'echo never');
        await _until(live.status, (s) => s == SessionStatus.running);
        await hub.dispose();
        gate.complete();
        Object? failure;
        try {
          await turn;
        } on Object catch (error) {
          failure = error;
        }

        expect(failure, isNot(isA<TypeError>()));
        expect(live.store.events.where((e) => e.kind == SessionEventKind.prompt), isEmpty);
      },
    );

    test('a crashed agent leaves no processes behind', () async {
      final hub = newHub();
      final chat = await newChat();
      final live = await hub.session(chat);
      await hub.prompt(chat, 'spawn');
      final pid = int.parse(File('${temp.path}/spawned.pid').readAsStringSync().trim());

      await hub.prompt(chat, 'crash');
      await _until(live.status, (s) => s == SessionStatus.error);
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (Process.runSync('kill', <String>['-0', '$pid']).exitCode == 0) {
        if (DateTime.now().isAfter(deadline)) fail('the spawned process survived the crash');
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(
        live.store.events.where((e) => e.payload['type'] == 'error'),
        hasLength(1),
        reason: 'one error event per failure',
      );
    });

    test('a permission request cannot be answered from another chat', () async {
      final hub = newHub();
      final chat = await newChat();
      final other = await newChat();
      final live = await hub.session(chat);

      final turn = hub.prompt(chat, 'permission');
      await _until(live.status, (s) => s == SessionStatus.awaitingPermission);
      final requestId =
          live.store.events
                  .singleWhere((e) => e.kind == SessionEventKind.permissionRequest)
                  .payload['requestId']!
              as String;

      expect(hub.resolvePermission(other, requestId, 'allow'), isFalse);
      expect(hub.resolvePermission(chat, requestId, 'reject'), isTrue);
      await turn;
      expect(_agentText(live), <String>['reject']);
    });

    test('a finished stop clears the force-stop offer and its timer', () async {
      final hub = newHub();
      final chat = await newChat();
      final live = await hub.session(chat);

      final turn = hub.prompt(chat, 'hang');
      await _until(live.status, (s) => s == SessionStatus.running);
      await hub.cancel(chat);
      await turn;
      await Future<void>.delayed(const Duration(milliseconds: 1500));

      expect(live.canForceStop.value, isFalse);
      expect(live.problem.value, isNull);
    });
  });

  group('a turn sent while the previous one is still closing', () {
    test('starts after the previous turn has saved its changed files', () async {
      final gate = Completer<void>();
      final observer = _SlowAfterObserver(gate.future);
      final hub = newHub(observers: <TurnObserver>[observer]);
      final chat = await newChat();
      final live = await hub.session(chat);

      final first = hub.prompt(chat, 'echo first');
      // The first turn is `idle` and still records its changed files.
      await observer.entered.future;
      expect(live.status.value, SessionStatus.idle);
      final second = hub.prompt(chat, 'echo second');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(live.store.events.where((e) => e.kind == SessionEventKind.prompt), hasLength(1));

      gate.complete();
      await Future.wait(<Future<void>>[first, second]);

      final kinds = <String>[
        for (final event in live.store.events)
          if (event.kind == SessionEventKind.prompt || event.kind == SessionEventKind.turnFiles)
            event.kind,
      ];
      expect(kinds, <String>[
        SessionEventKind.prompt,
        SessionEventKind.turnFiles,
        SessionEventKind.prompt,
        SessionEventKind.turnFiles,
      ]);
      expect(_agentText(live).join(), contains('second'));
    });

    test('an observer whose afterTurn throws does not block the next turn', () async {
      final hub = newHub(observers: <TurnObserver>[_ThrowingAfterObserver()]);
      final chat = await newChat();
      final live = await hub.session(chat);

      await expectLater(hub.prompt(chat, 'echo first'), throwsA(isA<StateError>()));
      expect(live.turn, isNull);

      await hub
          .prompt(chat, 'echo second')
          .catchError((Object _) {})
          .timeout(const Duration(seconds: 10));
      expect(_agentText(live).join(), 'firstsecond');
    });

    test(
      'the end of the previous turn does not forget the next one: dispose waits for it',
      () async {
        final gate = Completer<void>();
        final observer = _SlowAfterObserver(gate.future);
        final hub = newHub(observers: <TurnObserver>[observer]);
        final chat = await newChat();
        final live = await hub.session(chat);

        final first = hub.prompt(chat, 'echo first');
        await observer.entered.future;
        var secondDone = false;
        final second = hub.prompt(chat, 'hang').whenComplete(() => secondDone = true);
        gate.complete();
        await first;
        await _untilSent(live);

        expect(live.turn, isNotNull);
        await hub.dispose();
        expect(secondDone, isTrue);
        await second;
      },
    );
  });

  group('session context', () {
    late File requests;
    late AgentDefinition recordingAgent;

    setUp(() {
      requests = File('${temp.path}/requests-${DateTime.now().microsecondsSinceEpoch}.jsonl');
      recordingAgent = AgentDefinition(
        id: 'fake',
        displayName: fakeAgent.displayName,
        executable: fakeAgent.executable,
        loginArguments: fakeAgent.loginArguments,
        environment: <String, String>{
          ...fakeAgent.environment,
          'FAKE_AGENT_REQUESTS_FILE': requests.path,
        },
      );
    });

    List<Map<String, Object?>> recorded() => !requests.existsSync()
        ? const <Map<String, Object?>>[]
        : <Map<String, Object?>>[
            for (final line in requests.readAsLinesSync())
              if (line.isNotEmpty) jsonDecode(line) as Map<String, Object?>,
          ];

    final servers = <acp.McpServer>[
      acp.McpServerMcpServerHttp(
        acp.McpServerHttp(
          name: 'flutter_code_agent',
          url: 'http://127.0.0.1:1/mcp',
          headers: <acp.HttpHeader>[acp.HttpHeader(name: 'Authorization', value: 'Bearer t')],
        ),
      ),
      acp.McpServerStdioVariant(
        acp.McpServerStdio(
          name: 'dart',
          command: '/sdk/bin/dart',
          args: const <String>['mcp-server'],
          env: <acp.EnvVariable>[acp.EnvVariable(name: 'PATH', value: '/bin')],
        ),
      ),
    ];
    const meta = <String, Object?>{
      'systemPrompt': <String, Object?>{'append': 'Rules'},
      'claudeCode': <String, Object?>{
        'options': <String, Object?>{
          'allowedTools': <String>['mcp__flutter_code_agent__app_status'],
          'skills': <String>['proj'],
        },
      },
    };
    final expectedServers = <Object?>[for (final server in servers) server.toJson()];

    test('session/new carries the servers and meta of the provider', () async {
      final asked = <(int, String)>[];
      final hub = newHub(
        agent: recordingAgent,
        sessionContext: (sessionId, agent, _) async {
          asked.add((sessionId, agent.id));
          return SessionContext(servers: servers, meta: meta);
        },
      );
      final chat = await newChat();

      await hub.prompt(chat, 'echo hi');

      expect(asked, <(int, String)>[(chat, 'fake')]);
      final request = recorded().single;
      expect(request['method'], 'session/new');
      final params = request['params']! as Map<String, Object?>;
      expect(params['mcpServers'], expectedServers);
      expect(params['_meta'], meta);
    });

    test('session/load carries the servers and meta of the provider', () async {
      final chat = await newChat();
      await newHub(agent: recordingAgent).prompt(chat, 'echo one');
      await hubs.single.dispose();
      hubs.clear();
      requests.deleteSync();
      final asked = <int>[];
      final second = newHub(
        agent: recordingAgent,
        sessionContext: (sessionId, agent, _) async {
          asked.add(sessionId);
          return SessionContext(servers: servers, meta: meta);
        },
      );

      await second.prompt(chat, 'echo two');

      expect(asked, <int>[chat]);
      final request = recorded().single;
      expect(request['method'], 'session/load');
      final params = request['params']! as Map<String, Object?>;
      expect(params['mcpServers'], expectedServers);
      expect(params['_meta'], meta);
    });

    test('without a provider the session gets no servers and no meta', () async {
      final hub = newHub(agent: recordingAgent);
      final chat = await newChat();

      await hub.prompt(chat, 'echo hi');

      final params = recorded().single['params']! as Map<String, Object?>;
      expect(params['mcpServers'], isEmpty);
      expect(params.containsKey('_meta'), isFalse);
    });

    test('a provider that throws still lets the session start, without context', () async {
      final hub = newHub(
        agent: recordingAgent,
        sessionContext: (_, _, _) async => throw StateError('no project'),
      );
      final chat = await newChat();

      await hub.prompt(chat, 'echo hi');

      final request = recorded().single;
      expect(request['method'], 'session/new');
      final params = request['params']! as Map<String, Object?>;
      expect(params['mcpServers'], isEmpty);
      expect(params.containsKey('_meta'), isFalse);
      expect(_agentText(await hub.session(chat)).join(), 'hi');
    });
  });
}

final class _GateObserver implements TurnObserver {
  _GateObserver(this._gate);

  final Future<void> _gate;

  @override
  Future<Object?> beforeTurn(LiveSession session) async {
    await _gate;
    return null;
  }

  @override
  Future<Map<String, Object?>?> afterTurn(LiveSession session, Object? beforeToken) async => null;
}

/// Throws synchronously after every turn (not a failed future: `catchError` never sees it).
final class _ThrowingAfterObserver implements TurnObserver {
  @override
  Future<Object?> beforeTurn(LiveSession session) async => null;

  @override
  Future<Map<String, Object?>?> afterTurn(LiveSession session, Object? beforeToken) =>
      throw StateError('afterTurn failed');
}

/// Records the changed files of each turn; the first turn's recording waits for [_gate].
final class _SlowAfterObserver implements TurnObserver {
  _SlowAfterObserver(this._gate);

  final Future<void> _gate;
  final Completer<void> entered = Completer<void>();
  var _turns = 0;

  @override
  Future<Object?> beforeTurn(LiveSession session) async => null;

  @override
  Future<Map<String, Object?>?> afterTurn(LiveSession session, Object? beforeToken) async {
    final turn = ++_turns;
    if (turn == 1) {
      entered.complete();
      await _gate;
    }
    return <String, Object?>{'turn': turn};
  }
}
