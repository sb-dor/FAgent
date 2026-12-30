import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dart_acp_sdk/dart_acp_sdk.dart' show JsonRpcRequestException, McpServer;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/prompt_images.dart';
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
    temp = Directory.systemTemp.createTempSync('agent_hub_adoption_test');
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

  Map<String, Object?> listed(String id, {String? cwd, String? title}) => <String, Object?>{
    'sessionId': id,
    'cwd': cwd ?? temp.path,
    'title': ?title,
    'updatedAt': '2026-12-30T10:00:00.000Z',
  };
  Map<String, String> sessions(List<List<Map<String, Object?>>> pages) => <String, String>{
    'FAKE_AGENT_SESSIONS': jsonEncode(pages),
  };

  List<Map<String, Object?>> requestsOf(String method) => <Map<String, Object?>>[
    if (requests.existsSync())
      for (final line in requests.readAsLinesSync())
        if (jsonDecode(line)
            case {'method': final String name, 'params': final Map<String, Object?> params}
            when name == method)
          params,
  ];

  Future<SessionRow> rowOf(int chat) =>
      (database.select(database.sessionsTable)..where((s) => s.id.equals(chat))).getSingle();

  test('lists the sessions of the folder, all pages', () async {
    final hub = newHub(
      agentEnvironment: sessions(<List<Map<String, Object?>>>[
        <Map<String, Object?>>[listed('a', title: 'Cart'), listed('b', cwd: '/elsewhere')],
        const <Map<String, Object?>>[],
        <Map<String, Object?>>[listed('c')],
      ]),
    );
    final found = await hub.agentSessions('fake', temp.path);
    expect(found.map((session) => (session.id, session.title)), <(String, String)>[
      ('a', 'Cart'),
      ('c', ''),
    ]);
    expect(found.first.updatedAt?.toUtc(), DateTime.utc(2026, 12, 30, 10));
    expect(requestsOf('session/list').map((params) => params['cwd']).toSet(), <String>{
      temp.resolveSymbolicLinksSync(),
    });
  });

  test('stops asking an agent whose list has no end', () async {
    final hub = newHub(agentEnvironment: const <String, String>{'FAKE_AGENT_SESSIONS': 'endless'});
    expect(await hub.agentSessions('fake', temp.path), isEmpty);
    expect(requestsOf('session/list').length, lessThanOrEqualTo(20));
  });

  test('an agent that keeps no list has none', () async {
    final hub = newHub();
    expect(await hub.agentSessions('fake', temp.path), isEmpty);
    expect(requestsOf('session/list'), isEmpty);
  });

  test('an adopted session brings its history and goes on', () async {
    final hub = newHub();
    final chat = await newChat();
    await hub.adopt('old', into: chat, title: 'Cart');

    final live = await hub.session(chat);
    expect(live.status.value, SessionStatus.idle);
    expect(live.acpSessionId, 'old');
    expect(live.store.events.map((event) => event.kind), <String>[
      SessionEventKind.prompt,
      'agent_message_chunk',
    ]);
    final row = await rowOf(chat);
    expect((row.acpSessionId, row.title), ('old', 'Cart'));
    expect(requestsOf('session/new'), isEmpty);

    await hub.prompt(chat, 'echo more');
    await live.store.flush();
    final rows = await (database.select(
      database.sessionEventsTable,
    )..where((e) => e.sessionId.equals(chat))).get();
    expect(rows.map((row) => row.seq), live.store.events.map((event) => event.seq));
    expect(rows.length, greaterThan(2));
    expect(live.store.events.map((event) => event.seq).toSet(), hasLength(rows.length));
  });

  test('the images of an adopted session are kept as thumbnails', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
      const ui.Rect.fromLTWH(0, 0, 1000, 500),
      ui.Paint()..color = const ui.Color(0xFF336699),
    );
    final picture = await recorder.endRecording().toImage(1000, 500);
    final bytes = (await picture.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    final hub = newHub(
      agentEnvironment: <String, String>{'FAKE_AGENT_REPLAYED_IMAGE': base64Encode(bytes)},
    );
    final chat = await newChat();
    await hub.adopt('old', into: chat);

    final live = await hub.session(chat);
    await live.store.flush();
    expect(live.store.events.map((event) => event.kind), <String>[
      SessionEventKind.prompt,
      'agent_message_chunk',
    ]);
    final blocks = live.store.events.first.payload['prompt']! as List<Object?>;
    final image = (blocks.last! as Map<Object?, Object?>).cast<String, Object?>();
    expect(isJournaledThumbnail(image), isTrue);
    final codec = await ui.instantiateImageCodec(base64Decode(image['data']! as String));
    expect((await codec.getNextFrame()).image.width, 256);
  });

  test('an image that cannot be read is kept as the agent sent it', () async {
    final hub = newHub(
      agentEnvironment: <String, String>{
        'FAKE_AGENT_REPLAYED_IMAGE': base64Encode(<int>[1, 2]),
      },
    );
    final chat = await newChat();
    await hub.adopt('old', into: chat);
    final events = (await hub.session(chat)).store.events;
    expect(events, hasLength(2));
    expect('${events.first.payload}', contains(base64Encode(<int>[1, 2])));
  });

  test('its first message brings the rules it has not seen', () async {
    final prompts = File('${temp.path}/prompts-${DateTime.now().microsecondsSinceEpoch}.jsonl');
    final hub = newHub(
      sessionContext: (_, _, _) async =>
          const SessionContext(servers: <McpServer>[], firstMessageRules: 'Be kind'),
      agentEnvironment: <String, String>{'FAKE_AGENT_PROMPTS_FILE': prompts.path},
    );
    final chat = await newChat();
    await hub.adopt('old', into: chat);
    await hub.prompt(chat, 'echo more');
    expect(prompts.readAsStringSync(), contains('Be kind'));
  });

  test('a session that cannot be loaded leaves nothing open', () async {
    final hub = newHub();
    final chat = await newChat();
    await expectLater(hub.adopt('missing', into: chat), throwsA(isA<JsonRpcRequestException>()));
    expect(hub.opened(chat), isNull);
    expect((await rowOf(chat)).acpSessionId, isNull);
  });
}
