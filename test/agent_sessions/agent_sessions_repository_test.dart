import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/agent_sessions/data/agent_sessions_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_agent_binary.dart';

void main() {
  late Directory temp;
  late AgentDefinition fake;
  late ShellEnvironment environment;
  late AppDatabase database;
  late int projectId;
  late AgentHub hub;
  late AgentSessionsRepositoryImpl repository;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('agent_sessions_repository_test');
    fake = await compileFakeAgent(temp);
    environment = await ShellEnvironment.resolve();
  });

  tearDownAll(() => temp.deleteSync(recursive: true));

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    projectId = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: temp.path, name: 'project'));
    String pages(Map<String, String> sessions) => jsonEncode(<Object?>[
      <Object?>[
        for (final MapEntry(key: id, value: day) in sessions.entries)
          <String, Object?>{
            'sessionId': id,
            'cwd': temp.path,
            'title': 'Session $id',
            'updatedAt': '${day}T10:00:00Z',
          },
      ],
    ]);
    AgentDefinition agent(String id, String mode) => AgentDefinition(
      id: id,
      displayName: id,
      executable: fake.executable,
      loginArguments: fake.loginArguments,
      environment: <String, String>{'FAKE_AGENT_SESSIONS': mode},
    );
    hub = AgentHub(
      database: database,
      environment: environment,
      agents: <String, AgentDefinition>{
        'one': agent('one', pages(<String, String>{'a': '2026-12-01', 'missing': '2026-12-03'})),
        'two': agent('two', pages(<String, String>{'b': '2026-12-02'})),
        'twin': agent('twin', pages(<String, String>{'b': '2026-12-02'})),
        'broken': agent('broken', 'no JSON'),
      },
      connector: (definition, onPermission) => AgentConnection.start(
        definition: definition,
        environment: environment,
        onPermissionRequest: onPermission,
        initializeTimeout: const Duration(seconds: 20),
      ),
      cancelTimeout: const Duration(seconds: 1),
    );
    repository = AgentSessionsRepositoryImpl(database: database, hub: hub);
  });

  tearDown(() async {
    await hub.dispose();
    await database.close();
  });

  Future<List<SessionRow>> chats() => database.select(database.sessionsTable).get();

  test(
    'lists the sessions of all agents, the latest first, and names an agent that fails',
    () async {
      final list = await repository.sessions(projectId, <String>['one', 'two', 'broken']);
      expect(list.sessions.map((listed) => (listed.agentId, listed.session.id)), <(String, String)>[
        ('one', 'missing'),
        ('two', 'b'),
        ('one', 'a'),
      ]);
      expect(list.failures.keys, <String>['broken']);
    },
  );

  test('a session becomes a chat once and is not listed after that', () async {
    final listed = (await repository.sessions(projectId, <String>['two'])).sessions.single;
    final chat = await repository.adopt(projectId, listed);
    final row = (await chats()).single;
    expect(
      (row.id, row.projectId, row.agentId, row.acpSessionId, row.title),
      (chat, projectId, 'two', 'b', 'Session b'),
    );
    expect((await repository.sessions(projectId, <String>['two'])).sessions, isEmpty);
    expect(await repository.adopt(projectId, listed), chat);
    expect(await chats(), hasLength(1));
  });

  test('two agents that keep the same sessions give each of them once', () async {
    expect(
      (await repository.sessions(projectId, <String>[
        'two',
        'twin',
      ])).sessions.map((listed) => (listed.agentId, listed.session.id)),
      <(String, String)>[('two', 'b')],
    );
    final chat = await repository.adopt(projectId, (
      agentId: 'two',
      session: (await repository.sessions(projectId, <String>['two'])).sessions.single.session,
    ));
    final twin = await repository.sessions(projectId, <String>['twin']);
    expect(twin.sessions, isEmpty);
    expect(await chats(), hasLength(1));
    expect(chat, isPositive);
  });

  test('a session that does not open leaves no chat', () async {
    final listed = (await repository.sessions(projectId, <String>['one'])).sessions.first;
    await expectLater(repository.adopt(projectId, listed), throwsException);
    expect(await chats(), isEmpty);
  });
}
