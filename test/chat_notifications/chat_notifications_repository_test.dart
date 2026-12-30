import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/chat_notifications/data/chat_notifications_repository.dart';
import 'package:flutter_code_agent/chat_notifications/models/chat_alert.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_agent_binary.dart';
import '../support/memory_system_notifications.dart';

void main() {
  late Directory temp;
  late AgentDefinition fakeAgent;
  late ShellEnvironment environment;
  late AppDatabase database;
  late AgentHub hub;
  late ChatNotificationsRepositoryImpl repository;
  late int project;
  late int chat;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('chat_notifications_test');
    fakeAgent = await compileFakeAgent(temp);
    environment = await ShellEnvironment.resolve();
  });

  tearDownAll(() => temp.deleteSync(recursive: true));

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    project = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: temp.path, name: 'project'));
    chat = await database
        .into(database.sessionsTable)
        .insert(SessionsTableCompanion.insert(projectId: project, agentId: 'fake'));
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
    repository = ChatNotificationsRepositoryImpl(
      hub: hub,
      database: database,
      notifications: MemorySystemNotifications(),
    );
  });

  tearDown(() async {
    await hub.dispose();
    await database.close();
  });

  /// Sends [prompt] and returns what the chat tells once it reaches [status].
  Future<ChatAlert?> alertOf(String prompt, SessionStatus status) async {
    final reached = repository
        .statusChanges()
        .firstWhere((change) => change.to == status && change.from == SessionStatus.running)
        .timeout(const Duration(seconds: 20));
    final turn = hub.prompt(chat, prompt).catchError((Object _) {});
    await reached;
    final alert = await repository.describe(chat, status);
    if (status == SessionStatus.awaitingPermission) await hub.cancel(chat);
    await turn;
    return alert;
  }

  test('a finished turn, a question and a permission in the words of the agent', () async {
    final finished = await alertOf('echo hi', SessionStatus.idle);
    expect(finished?.kind, ChatAlertKind.finished);
    expect(finished?.title, isNotEmpty);
    expect(finished?.text, isNull);

    final question = await alertOf('question one', SessionStatus.awaitingPermission);
    expect(question?.kind, ChatAlertKind.question);
    expect(question?.text, 'How should the cart be stored?');

    final permission = await alertOf('permission', SessionStatus.awaitingPermission);
    expect(permission?.kind, ChatAlertKind.permission);
    expect(permission?.text, isNotEmpty);
  });

  test('a crash is a failure with its reason', () async {
    final failed = await alertOf('crash', SessionStatus.error);
    expect(failed?.kind, ChatAlertKind.failed);
    expect(failed?.text, isNotEmpty);
    expect(failed?.text, isNot(contains('\n')));
  });

  test('a chat that went on or was deleted has nothing to tell', () async {
    final live = await hub.session(chat);
    // The agent of a finished turn may be gone already.
    expect((await repository.describe(chat, SessionStatus.idle))?.kind, ChatAlertKind.finished);
    hub.debugMove(live, SessionStatus.starting);
    expect(await repository.describe(chat, SessionStatus.idle), isNull);
    expect(await repository.describe(chat + 1, SessionStatus.idle), isNull);
    expect(await repository.chatOf(chat), (projectId: project, sessionId: chat));
    final side = await database
        .into(database.sessionsTable)
        .insert(
          SessionsTableCompanion.insert(
            projectId: project,
            agentId: 'fake',
            sideOf: Value<int?>(chat),
          ),
        );
    // A side chat is shown over its chat.
    expect(await repository.chatOf(side), (projectId: project, sessionId: chat));
    expect(await repository.chatOf(side + 1), isNull);
  });
}
