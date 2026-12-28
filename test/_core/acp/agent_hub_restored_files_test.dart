import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/restored_files.dart';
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
    temp = Directory.systemTemp.createTempSync('agent_hub_restored_test');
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

  /// The text of the note in [prompt], or `null` without one.
  String? note(List<Map<String, Object?>> prompt) {
    final blocks = prompt.where(isRestoredFilesResource).toList();
    if (blocks.isEmpty) return null;
    expect(blocks, hasLength(1));
    return (blocks.single['resource']! as Map<Object?, Object?>)['text']! as String;
  }

  Future<void> restore(LiveSession live, Map<String, (String?, String?)> files) => live.store
      .addDurable(SessionEventOrigin.app, SessionEventKind.restoredFiles, <String, Object?>{
        'root': '/p',
        'files': <Object?>[
          for (final MapEntry(key: path, value: (before, after)) in files.entries)
            <String, Object?>{'path': path, 'before': before, 'after': after},
        ],
      });

  test('the next prompt, and only that one, tells the agent what was restored', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    await hub.prompt(chat, 'echo one');
    await restore(live, const <String, (String?, String?)>{
      'a.dart': ('2', '1'),
      'new.dart': ('1', null),
      'gone.dart': (null, '1'),
    });

    await hub.prompt(chat, 'echo two');
    await hub.prompt(chat, 'echo three');

    final prompts = _prompts(live);
    expect(note(prompts[0]), isNull);
    expect(prompts[1].first, <String, Object?>{'type': 'text', 'text': 'echo two'});
    expect(
      note(prompts[1]),
      allOf(
        contains('Now with other content:\n- /p/a.dart'),
        contains('Deleted:\n- /p/new.dart'),
        contains('There again:\n- /p/gone.dart'),
      ),
    );
    expect(note(prompts[2]), isNull);
  });

  test('a restore that was undone is not worth a note', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    await hub.prompt(chat, 'echo one');
    await restore(live, const <String, (String?, String?)>{'a': ('2', '1'), 'b': ('2', '1')});
    await restore(live, const <String, (String?, String?)>{'a': ('1', '2')});

    await hub.prompt(chat, 'echo two');

    expect(note(_prompts(live).last), allOf(contains('/p/b'), isNot(contains('/p/a'))));
  });

  test('a prompt that never reached the agent is repeated with one note', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    await hub.prompt(chat, 'echo one');
    await restore(live, const <String, (String?, String?)>{'a': ('2', '1')});
    await hub.prompt(chat, 'auth');
    expect(live.status.value, SessionStatus.needsAuth);
    await hub.authenticate('fake', 'browser-login');
    await _until(live.status, (s) => s == SessionStatus.cold);

    await hub.retryPrompt(chat);

    expect(note(_prompts(live).last), contains('/p/a'));
  });

  test('whileIdle refuses while an agent works in the folder', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    final turn = hub.prompt(chat, 'hang');
    await _until(live.status, (s) => s == SessionStatus.running);

    await expectLater(
      hub.whileIdle(temp.path, () async => fail('must not run')),
      throwsA(isA<FilesInUseException>()),
    );
    // Another folder has nothing to do with it.
    expect(await hub.whileIdle('/elsewhere', () async => 1), 1);

    while (live.preparingTurn.value) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await hub.cancel(chat);
    await turn;
    expect(await hub.whileIdle(temp.path, () async => 2), 2);
  });

  test('a prompt sent during whileIdle waits and knows what was restored', () async {
    final hub = newHub();
    final chat = await newChat();
    final live = await hub.session(chat);
    await hub.prompt(chat, 'echo one');
    final gate = Completer<void>();
    final action = hub.whileIdle(temp.path, () async {
      await gate.future;
      await restore(live, const <String, (String?, String?)>{'a': ('2', '1')});
    });
    final turn = hub.prompt(chat, 'echo two');
    await _until(live.status, (s) => s == SessionStatus.running);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(_prompts(live), hasLength(1));

    gate.complete();
    await action;
    await turn;

    expect(note(_prompts(live).last), contains('/p/a'));
  });

  test('whileIdle holds only the chats of its own folder', () async {
    final hub = newHub();
    final live = await hub.session(await newChat());
    final elsewhere = Directory.systemTemp.createTempSync('elsewhere');
    addTearDown(() => elsewhere.deleteSync(recursive: true));
    final gate = Completer<void>();
    final held = hub.whileIdle(elsewhere.path, () => gate.future);

    await hub.prompt(live.id, 'hello').timeout(const Duration(seconds: 15));
    await hub.whileIdle(temp.path, () async {}).timeout(const Duration(seconds: 5));
    gate.complete();
    await held;
  });

  test('whileIdle refuses while an agent works in a folder around it', () async {
    final hub = newHub();
    final live = await hub.session(await newChat());
    final inside = Directory('${temp.path}/inside')..createSync();
    live.status.value = SessionStatus.running;
    await expectLater(hub.whileIdle(inside.path, () async {}), throwsA(isA<FilesInUseException>()));
    live.status.value = SessionStatus.idle;
  });

  test('closing the hub waits for the files', () async {
    final hub = newHub();
    var done = false;
    final held = hub.whileIdle(temp.path, () async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      done = true;
    });
    await hub.dispose();
    expect(done, isTrue);
    await held;
  });

  test('only an answer to the prompt tells that the agent knows', () {
    SessionEvent event(
      int seq,
      SessionEventOrigin origin,
      String kind,
      Map<String, Object?> data,
    ) => SessionEvent(
      seq: seq,
      origin: origin,
      kind: kind,
      payload: data,
      createdAt: DateTime(2026),
    );
    final events = <SessionEvent>[
      event(1, SessionEventOrigin.app, SessionEventKind.restoredFiles, const <String, Object?>{
        'root': '/p',
        'files': <Object?>[
          <String, Object?>{'path': 'a', 'before': '100644 1', 'after': '100644 2'},
        ],
      }),
      event(2, SessionEventOrigin.user, SessionEventKind.prompt, const <String, Object?>{}),
      event(3, SessionEventOrigin.agent, 'config_option_update', const <String, Object?>{}),
    ];
    expect(restoredFilesNote(events), isNotNull);
    expect(
      restoredFilesNote(<SessionEvent>[
        ...events,
        event(4, SessionEventOrigin.agent, 'agent_message_chunk', const <String, Object?>{}),
        event(5, SessionEventOrigin.user, SessionEventKind.prompt, const <String, Object?>{}),
      ]),
      isNull,
    );
  });

  test('a failed action of whileIdle lets the next prompt go', () async {
    final hub = newHub();
    final chat = await newChat();
    await expectLater(
      hub.whileIdle(temp.path, () async => throw StateError('disk')),
      throwsStateError,
    );
    await hub.prompt(chat, 'echo one');
    expect(_prompts(await hub.session(chat)), hasLength(1));
  });
}
