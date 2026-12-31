import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/session_context.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_agent_binary.dart';

void main() {
  late Directory temp;
  late AgentDefinition compiled;
  late ShellEnvironment environment;
  late AppDatabase database;
  late int projectId;
  late File requests;
  final hubs = <AgentHub>[];

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('agent_hub_fork_test');
    compiled = await compileFakeAgent(temp);
    environment = await ShellEnvironment.resolve();
  });

  tearDownAll(() => temp.deleteSync(recursive: true));

  setUp(() async {
    requests = File('${temp.path}/requests-${DateTime.now().microsecondsSinceEpoch}.jsonl');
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
    SessionContextProvider? sessionContext,
    RulesChannel rulesChannel = RulesChannel.firstMessage,
    Map<String, String> agentEnvironment = const <String, String>{},
  }) {
    final agent = AgentDefinition(
      id: 'fake',
      displayName: compiled.displayName,
      executable: compiled.executable,
      loginArguments: compiled.loginArguments,
      rulesChannel: rulesChannel,
      environment: <String, String>{'FAKE_AGENT_REQUESTS_FILE': requests.path, ...agentEnvironment},
    );
    final hub = AgentHub(
      database: database,
      environment: environment,
      agents: <String, AgentDefinition>{'fake': agent},
      sessionContext: sessionContext,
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

  const forks = <String, String>{'FAKE_AGENT_FORK': 'on'};

  List<Map<String, Object?>> requestsOf(String method) => <Map<String, Object?>>[
    if (requests.existsSync())
      for (final line in requests.readAsLinesSync())
        if (jsonDecode(line)
            case {'method': final String name, 'params': final Map<String, Object?> params}
            when name == method)
          params,
  ];

  Object? currentOf(LiveSession live, String option) =>
      live.configOptions.value.singleWhere((o) => o['id'] == option)['currentValue'];

  Future<String?> acpIdOf(int chat) async => (await (database.select(
    database.sessionsTable,
  )..where((s) => s.id.equals(chat))).getSingle()).acpSessionId;

  test('a fork has the history and an agent session of its own, and goes on', () async {
    final hub = newHub(agentEnvironment: forks);
    final source = await hub.session(await newChat());
    await hub.prompt(source.id, 'echo hello');
    final history = source.store.events;

    final fork = await newChat();
    await hub.fork(source.id, into: fork);

    final live = await hub.session(fork);
    expect(live.status.value, SessionStatus.idle);
    expect(live.acpSessionId, 'f0');
    expect(await acpIdOf(fork), 'f0');
    expect(requestsOf('session/fork').single['sessionId'], source.acpSessionId);
    expect(requestsOf('session/fork').single['cwd'], temp.path);
    expect(live.store.events.map((e) => (e.seq, e.kind)), history.map((e) => (e.seq, e.kind)));
    expect(live.store.events.map((e) => e.createdAt), history.map((e) => e.createdAt));

    await hub.prompt(fork, 'echo more');
    expect(live.store.events.length, greaterThan(history.length));
    expect(source.store.events.length, history.length);
    // Also what is on disk has every event once.
    await live.store.flush();
    final rows = await (database.select(
      database.sessionEventsTable,
    )..where((e) => e.sessionId.equals(fork))).get();
    expect(rows.map((row) => row.seq).toSet(), hasLength(live.store.events.length));
  });

  test('a chat that was not opened in this run is forked too', () async {
    final hub = newHub(agentEnvironment: forks);
    final chat = await newChat(acpSessionId: 'old');
    final fork = await newChat();
    await hub.fork(chat, into: fork);

    expect(requestsOf('session/fork').single['sessionId'], 'old');
    expect((await hub.session(fork)).acpSessionId, 'f0');
    // Its own agent session was not needed.
    expect((await hub.session(chat)).status.value, SessionStatus.cold);
  });

  test('it takes over the settings of the chat, but not a mode that accepts everything', () async {
    final hub = newHub(agentEnvironment: forks);
    final source = await hub.session(await newChat());
    await hub.prompt(source.id, 'echo hello');
    await hub.setConfigOption(source.id, 'model', 'm2');
    await hub.setConfigOption(source.id, 'mode', 'acceptEdits');
    final first = await newChat();
    await hub.fork(source.id, into: first);
    expect(currentOf(await hub.session(first), 'model'), 'm2');
    expect(currentOf(await hub.session(first), 'mode'), 'acceptEdits');

    await hub.setConfigOption(source.id, 'mode', LiveSession.bypassMode);
    final second = await newChat();
    await hub.fork(source.id, into: second);
    expect(currentOf(await hub.session(second), 'mode'), 'default');
    expect((await hub.session(second)).bypassAcknowledged.value, isFalse);
  });

  test('the files of copied turns are marked: their snapshots stay with the chat', () async {
    final hub = newHub(agentEnvironment: forks);
    final source = await hub.session(await newChat());
    await hub.prompt(source.id, 'echo hello');
    for (final kind in <String>[SessionEventKind.turnFiles, SessionEventKind.restoredFiles]) {
      await source.store.addDurable(SessionEventOrigin.app, kind, <String, Object?>{'root': '/p'});
    }
    final fork = await newChat();
    await hub.fork(source.id, into: fork);

    final events = (await hub.session(fork)).store.events;
    for (final event in events) {
      final files =
          event.kind == SessionEventKind.turnFiles || event.kind == SessionEventKind.restoredFiles;
      expect(isCopiedEvent(event), files, reason: event.kind);
    }
    expect(source.store.events.any(isCopiedEvent), isFalse);
  });

  test('a prompt sent to the chat meanwhile waits and is not in the fork', () async {
    final hub = newHub(agentEnvironment: <String, String>{'FAKE_AGENT_FORK': 'slow'});
    final source = await hub.session(await newChat());
    await hub.prompt(source.id, 'echo hello');
    final length = source.store.events.length;
    final fork = await newChat();
    final forked = hub.fork(source.id, into: fork);
    await hub.prompt(source.id, 'echo later');
    await forked;

    expect((await hub.session(fork)).store.events, hasLength(length));
    expect(source.store.events.length, greaterThan(length));
  });

  test('the chat is busy while it is copied, and then as before', () async {
    final hub = newHub(agentEnvironment: <String, String>{'FAKE_AGENT_FORK': 'slow'});
    final source = await hub.session(await newChat());
    await hub.prompt(source.id, 'echo hello');
    final statuses = <SessionStatus>[];
    source.status.addListener(() => statuses.add(source.status.value));
    await hub.fork(source.id, into: await newChat());

    expect(statuses, hasLength(2));
    expect(statuses.first.isBusy, isTrue);
    expect(statuses.last, SessionStatus.idle);
  });

  test('what the agent tells of the copy at once comes after the history', () async {
    final hub = newHub(agentEnvironment: <String, String>{'FAKE_AGENT_FORK': 'early'});
    final source = await hub.session(await newChat());
    await hub.prompt(source.id, 'echo hello');
    final history = source.store.events;
    final fork = await newChat();
    await hub.fork(source.id, into: fork);

    final live = await hub.session(fork);
    while (live.store.events.length == history.length) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final kinds = live.store.events.map((e) => e.kind).toList();
    expect(kinds.take(history.length), history.map((e) => e.kind));
    expect(kinds.last, 'agent_message_chunk');
    expect('${live.store.events.last.payload}', contains('a word of the agent'));
    await live.store.flush();
    final rows = await (database.select(
      database.sessionEventsTable,
    )..where((e) => e.sessionId.equals(fork))).get();
    expect(rows, hasLength(kinds.length));
  });

  test('a copy has the commands of the chat until the agent tells its own', () async {
    final hub = newHub(agentEnvironment: forks);
    final source = await hub.session(await newChat());
    await hub.prompt(source.id, 'echo hello');
    source.availableCommands.value = <Map<String, Object?>>[
      <String, Object?>{'name': 'review', 'description': ''},
    ];
    final fork = await newChat();
    await hub.fork(source.id, into: fork);
    expect((await hub.session(fork)).availableCommands.value.single['name'], 'review');
  });

  test('a chat whose agent works is not forked', () async {
    final hub = newHub(agentEnvironment: forks);
    final source = await hub.session(await newChat());
    final turn = hub.prompt(source.id, 'hang');
    while (source.status.value != SessionStatus.running || source.preparingTurn.value) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final fork = await newChat();
    await expectLater(hub.fork(source.id, into: fork), throwsA(isA<AgentBusyException>()));
    expect(hub.opened(fork), isNull);
    expect(requestsOf('session/fork'), isEmpty);
    await hub.cancel(source.id);
    await turn;
  });

  test('a fork the agent refuses leaves nothing open, and the chat as it was', () async {
    final hub = newHub(agentEnvironment: <String, String>{'FAKE_AGENT_FORK': 'refuse'});
    final source = await hub.session(await newChat());
    await hub.prompt(source.id, 'echo hello');
    final fork = await newChat();
    await expectLater(hub.fork(source.id, into: fork), throwsA(anything));

    expect(hub.opened(fork), isNull);
    expect(await acpIdOf(fork), isNull);
    expect(source.status.value, SessionStatus.idle);
    await hub.prompt(source.id, 'echo still here');
  });

  test('an agent that cannot fork is not asked', () async {
    final hub = newHub();
    final source = await hub.session(await newChat());
    await hub.prompt(source.id, 'echo hello');
    final fork = await newChat();
    final changes = <SessionStatus>[];
    final listening = hub.statusChanges
        .where((change) => change.sessionId == fork)
        .listen((change) => changes.add(change.to));
    addTearDown(listening.cancel);
    await expectLater(hub.fork(source.id, into: fork), throwsA(isA<ForkNotSupportedException>()));
    // Whoever counts the chats that work hears that this one stopped.
    expect(changes.last.isBusy, isFalse);
    expect(requestsOf('session/fork'), isEmpty);
    expect(hub.opened(fork), isNull);
  });

  test('the agent gets the servers and rules of the new chat', () async {
    final asked = <int>[];
    final hub = newHub(
      agentEnvironment: forks,
      rulesChannel: RulesChannel.systemPrompt,
      sessionContext: (sessionId, agent, _) async {
        asked.add(sessionId);
        return const SessionContext(servers: [], systemPrompt: 'My rules');
      },
    );
    final chat = await newChat(acpSessionId: 'old');
    final fork = await newChat();
    await hub.fork(chat, into: fork);

    expect(asked, <int>[fork]);
    expect('${requestsOf('session/fork').single['systemPrompt']}', contains('My rules'));
  });
}
