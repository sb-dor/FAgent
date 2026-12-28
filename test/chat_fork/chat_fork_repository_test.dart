import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/chat_fork/data/chat_fork_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_agent_binary.dart';

void main() {
  late Directory temp;
  late AgentDefinition fake;
  late ShellEnvironment environment;
  late AppDatabase database;
  late int projectId;
  late AgentHub hub;
  late ChatForkRepositoryImpl repository;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('chat_fork_repository_test');
    fake = await compileFakeAgent(temp);
    environment = await ShellEnvironment.resolve();
  });

  tearDownAll(() => temp.deleteSync(recursive: true));

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    projectId = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: temp.path, name: 'project'));
    AgentDefinition agent(String id, String mode) => AgentDefinition(
      id: id,
      displayName: id,
      executable: fake.executable,
      loginArguments: fake.loginArguments,
      environment: <String, String>{'FAKE_AGENT_FORK': mode},
    );
    hub = AgentHub(
      database: database,
      environment: environment,
      agents: <String, AgentDefinition>{
        'forks': agent('forks', 'on'),
        'refuses': agent('refuses', 'refuse'),
      },
      connector: (definition, onPermission) => AgentConnection.start(
        definition: definition,
        environment: environment,
        onPermissionRequest: onPermission,
        initializeTimeout: const Duration(seconds: 20),
      ),
      cancelTimeout: const Duration(seconds: 1),
    );
    repository = ChatForkRepositoryImpl(database: database, hub: hub);
  });

  tearDown(() async {
    await hub.dispose();
    await database.close();
  });

  Future<int> newChat(String agentId) => database
      .into(database.sessionsTable)
      .insert(
        SessionsTableCompanion.insert(
          projectId: projectId,
          agentId: agentId,
          title: const Value<String>('Cart'),
          bypassAllowedAt: Value<DateTime?>(DateTime(2026)),
        ),
      );

  Future<List<SessionRow>> chats() => database.select(database.sessionsTable).get();

  test(
    'a fork is a chat of the same project and agent, with its skills and its own name',
    () async {
      final chat = await newChat('forks');
      await database
          .into(database.chatSkillStatesTable)
          .insert(
            ChatSkillStatesTableCompanion.insert(
              sessionId: chat,
              skillId: 'skill:a',
              enabled: false,
            ),
          );
      await hub.prompt(chat, 'echo hello');

      final id = await repository.fork(chat, title: 'Cart (fork)');

      final row = (await chats()).singleWhere((row) => row.id == id);
      expect(id, isNot(chat));
      expect(row.projectId, projectId);
      expect(row.agentId, 'forks');
      expect(row.title, 'Cart (fork)');
      expect(row.acpSessionId, 'f0');
      // Allowing every action was said to the other chat.
      expect(row.bypassAllowedAt, isNull);
      final skills = await (database.select(
        database.chatSkillStatesTable,
      )..where((s) => s.sessionId.equals(id))).get();
      expect(skills.map((s) => (s.skillId, s.enabled)), <(String, bool)>[('skill:a', false)]);
      expect((await hub.session(id)).status.value, SessionStatus.idle);

      // The new chat keeps its name with its next message.
      await hub.prompt(id, 'echo more');
      expect((await chats()).singleWhere((row) => row.id == id).title, 'Cart (fork)');
    },
  );

  test('a fork that fails leaves no chat behind', () async {
    final chat = await newChat('refuses');
    await hub.prompt(chat, 'echo hello');
    await expectLater(repository.fork(chat, title: 'Cart (fork)'), throwsA(anything));
    expect((await chats()).map((row) => row.id), <int>[chat]);
  });

  test('a chat whose agent works is kept as it is', () async {
    final chat = await newChat('forks');
    final live = await hub.session(chat);
    final turn = hub.prompt(chat, 'hang');
    while (live.status.value != SessionStatus.running || live.preparingTurn.value) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await expectLater(
      repository.fork(chat, title: 'Cart (fork)'),
      throwsA(isA<AgentBusyException>()),
    );
    expect(await chats(), hasLength(1));
    await hub.cancel(chat);
    await turn;
  });
}
