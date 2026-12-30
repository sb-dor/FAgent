import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/chat_queue/queued_chats.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/chat_fork/data/chat_fork_repository.dart';
import 'package:flutter_code_agent/sessions/data/sessions_repository.dart';
import 'package:flutter_code_agent/side_chat/data/side_chat_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_agent_binary.dart';
import '../support/until.dart';

final class _Queues implements IQueuedChats {
  final List<int> discarded = <int>[];

  @override
  void discard(int sessionId) => discarded.add(sessionId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory temp;
  late AgentDefinition fake;
  late ShellEnvironment environment;
  late AppDatabase database;
  late int chat;
  late AgentHub hub;
  late _Queues queues;
  late SideChatRepositoryImpl repository;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('side_chat_repository_test');
    fake = await compileFakeAgent(temp);
    environment = await ShellEnvironment.resolve();
  });

  tearDownAll(() => temp.deleteSync(recursive: true));

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    final projectId = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: temp.path, name: 'project'));
    hub = AgentHub(
      database: database,
      environment: environment,
      agents: <String, AgentDefinition>{
        'forks': AgentDefinition(
          id: 'forks',
          displayName: 'forks',
          executable: fake.executable,
          loginArguments: fake.loginArguments,
          environment: const <String, String>{'FAKE_AGENT_FORK': 'on'},
        ),
      },
      connector: (definition, onPermission) => AgentConnection.start(
        definition: definition,
        environment: environment,
        onPermissionRequest: onPermission,
        initializeTimeout: const Duration(seconds: 20),
      ),
      cancelTimeout: const Duration(seconds: 1),
    );
    queues = _Queues();
    repository = SideChatRepositoryImpl(
      database: database,
      hub: hub,
      queuedChats: queues,
      forks: ChatForkRepositoryImpl(database: database, hub: hub),
    );
    chat = await database
        .into(database.sessionsTable)
        .insert(
          SessionsTableCompanion.insert(
            projectId: projectId,
            agentId: 'forks',
            title: const Value<String>('Cart'),
          ),
        );
    await hub.prompt(chat, 'echo hello');
  });

  tearDown(() async {
    await hub.dispose();
    await database.close();
  });

  Future<List<SessionRow>> chats() => database.select(database.sessionsTable).get();

  test('a side chat is a copy beside its chat; kept, it is a chat like any other', () async {
    final side = await repository.open(chat, title: 'Cart (side question)');

    var row = (await chats()).singleWhere((row) => row.id == side);
    expect(row.sideOf, chat);
    expect(row.title, 'Cart (side question)');
    expect(row.acpSessionId, 'f0');

    await repository.keep(side);
    row = (await chats()).singleWhere((row) => row.id == side);
    expect(row.sideOf, isNull);

    // Closed after all: it is no side chat any more.
    await repository.close(side);
    expect(await chats(), hasLength(2));
  });

  test('closing deletes the copy and what waits in it', () async {
    final side = await repository.open(chat, title: 'side');
    await repository.close(side);
    expect((await chats()).map((row) => row.id), <int>[chat]);
    expect(queues.discarded, <int>[side]);
    // Nor does the hub keep its history.
    expect(hub.opened(side), isNull);
  });

  test('closing stops the agent first', () async {
    final side = await repository.open(chat, title: 'side');
    final live = await hub.session(side);
    final turn = hub.prompt(side, 'hang');
    await until(() => live.status.value == SessionStatus.running && !live.preparingTurn.value);

    await repository.close(side);
    await turn;
    expect(live.status.value, SessionStatus.disposed);
    expect(hub.opened(side), isNull);
    expect((await chats()).map((row) => row.id), <int>[chat]);
  });

  test('what an earlier run of the app left is deleted', () async {
    await repository.open(chat, title: 'side');
    await repository.deleteLeftovers();
    expect((await chats()).map((row) => row.id), <int>[chat]);
  });

  test('a chat is not deleted or put away while the agent works beside it', () async {
    final sessions = SessionsRepositoryImpl(database: database, hub: hub, queuedChats: queues);
    final side = await repository.open(chat, title: 'side');
    final live = await hub.session(side);
    final turn = hub.prompt(side, 'hang');
    await until(() => live.status.value == SessionStatus.running && !live.preparingTurn.value);

    await expectLater(sessions.delete(chat), throwsA(isA<ChatBusyException>()));
    await expectLater(sessions.archive(chat), throwsA(isA<ChatBusyException>()));
    await hub.cancel(side);
    await turn;
    await sessions.delete(chat);
    expect(await chats(), isEmpty);
    expect(queues.discarded, unorderedEquals(<int>[chat, side]));
  });
}
