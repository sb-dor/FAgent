import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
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

/// The content blocks of every prompt in the journal of [live], in order.
List<List<Map<String, Object?>>> _prompts(LiveSession live) => <List<Map<String, Object?>>>[
  for (final event in live.store.events)
    if (event.kind == SessionEventKind.prompt)
      <Map<String, Object?>>[
        for (final block in event.payload['prompt']! as List<Object?>)
          (block! as Map<Object?, Object?>).cast<String, Object?>(),
      ],
];

void main() {
  late Directory temp;
  late AgentDefinition compiled;
  late ShellEnvironment environment;
  late AppDatabase database;
  late int projectId;
  late File requests;
  final hubs = <AgentHub>[];

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('agent_hub_steering_test');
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

  /// The params of the messages sent with `_session/steering`.
  List<Map<String, Object?>> steered() => <Map<String, Object?>>[
    if (requests.existsSync())
      for (final line in requests.readAsLinesSync())
        if (jsonDecode(line) case {
          'method': '_session/steering',
          'params': final Map<String, Object?> params,
        })
          params,
  ];

  /// What the agent wrote, one entry for each message.
  List<String> answers(LiveSession live) {
    final texts = <String, String>{};
    for (final event in live.store.events) {
      if (event.kind != 'agent_message_chunk') continue;
      final update = (event.payload['params']! as Map<Object?, Object?>)['update']! as Map;
      texts.update(
        '${update['messageId']}',
        (text) => '$text${(update['content'] as Map)['text']}',
        ifAbsent: () => '${(update['content'] as Map)['text']}',
      );
    }
    return texts.values.toList();
  }

  /// A chat whose turn runs and waits for a message.
  Future<(LiveSession, Future<void>)> working(AgentHub hub) async {
    final live = await hub.session(await newChat());
    final turn = hub.prompt(live.id, 'steerable');
    await _until(live.status, (status) => status == SessionStatus.running);
    await _until(live.preparingTurn, (preparing) => !preparing);
    while (answers(live).isEmpty) {
      await live.store.added.first.timeout(const Duration(seconds: 15));
    }
    return (live, turn);
  }

  Map<String, String> steering(String how) => <String, String>{'FAKE_AGENT_STEERING': how};

  test('a message goes into the running turn and into the journal', () async {
    final hub = newHub(agentEnvironment: steering('on'));
    final (live, turn) = await working(hub);
    expect(live.canSteer.value, isTrue);

    const link = <String, Object?>{'type': 'resource_link', 'uri': 'file:///a', 'name': 'a'};
    expect(await hub.steer(live.id, 'more', resources: const [link]), isTrue);
    await turn;

    expect(answers(live), <String>['working', 'steered: more']);
    expect(live.status.value, SessionStatus.idle);
    expect(_prompts(live), <Object>[
      <Object>[
        <String, Object?>{'type': 'text', 'text': 'steerable'},
      ],
      <Object>[
        <String, Object?>{'type': 'text', 'text': 'more'},
        link,
      ],
    ]);
    // Without this the adapters would start a turn of their own when none runs.
    expect(steered().single['_meta'], <String, Object?>{
      'steering': <String, Object?>{'idleBehavior': 'promptRequired'},
    });
  });

  test('without a running turn nothing is sent', () async {
    final hub = newHub(agentEnvironment: steering('on'));
    final live = await hub.session(await newChat());
    expect(await hub.steer(live.id, 'more'), isFalse);

    await hub.prompt(live.id, 'echo hi');
    expect(await hub.steer(live.id, 'more'), isFalse);
    expect(steered(), isEmpty);
    expect(_prompts(live), hasLength(1));
  });

  test('a message the agent did not take leaves no trace', () async {
    final hub = newHub(agentEnvironment: steering('late'));
    final (live, turn) = await working(hub);

    expect(await hub.steer(live.id, 'more'), isFalse);
    expect(steered(), hasLength(1));
    expect(_prompts(live), hasLength(1));
    await hub.cancel(live.id);
    await turn;
  });

  test('a message the agent refuses is an error and leaves no trace', () async {
    final hub = newHub(agentEnvironment: steering('refuse'));
    final (live, turn) = await working(hub);

    await expectLater(hub.steer(live.id, 'more'), throwsA(isA<Exception>()));
    expect(_prompts(live), hasLength(1));
    expect(live.status.value, SessionStatus.running);
    await hub.cancel(live.id);
    await turn;
  });

  test('an agent that does not declare steering is not asked', () async {
    final hub = newHub();
    final (live, turn) = await working(hub);
    expect(live.canSteer.value, isFalse);

    expect(await hub.steer(live.id, 'more'), isFalse);
    expect(steered(), isEmpty);
    await hub.cancel(live.id);
    await turn;
  });
}
