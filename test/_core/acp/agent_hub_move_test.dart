import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_agent_binary.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory temp;
  late AgentDefinition fake;
  late ShellEnvironment environment;
  late AppDatabase database;
  late AgentHub hub;
  late File requests;
  late String copy;
  late int projectId;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('agent_hub_move_test');
    fake = await compileFakeAgent(temp);
    environment = await ShellEnvironment.resolve();
  });

  tearDownAll(() => temp.deleteSync(recursive: true));

  setUp(() async {
    requests = File('${temp.path}/requests.jsonl');
    if (requests.existsSync()) requests.deleteSync();
    copy = (Directory('${temp.path}/copy')..createSync()).path;
    database = AppDatabase(NativeDatabase.memory());
    projectId = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: temp.path, name: 'project'));
    hub = AgentHub(
      database: database,
      environment: environment,
      agents: <String, AgentDefinition>{
        'fake': AgentDefinition(
          id: 'fake',
          displayName: 'fake',
          executable: fake.executable,
          environment: <String, String>{'FAKE_AGENT_REQUESTS_FILE': requests.path},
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
  });

  tearDown(() async {
    await hub.dispose();
    await database.close();
  });

  Future<int> newChat() => database
      .into(database.sessionsTable)
      .insert(
        SessionsTableCompanion.insert(
          projectId: projectId,
          agentId: 'fake',
          acpSessionId: const Value<String?>.absent(),
        ),
      );

  /// The folder the agent was given for its session.
  String? cwd() {
    for (final line in requests.readAsLinesSync().where((line) => line.isNotEmpty)) {
      if (jsonDecode(line) case {
        'method': 'session/new',
        'params': {'cwd': final String cwd},
      }) {
        return cwd;
      }
    }
    return null;
  }

  test('a chat that has not started works in the folder it was moved to', () async {
    final chat = await newChat();
    final live = await hub.session(chat);

    expect(await hub.moveTo(chat, copy), isTrue);

    expect(hub.opened(chat), same(live));
    expect(live.cwd, copy);
    await hub.prompt(chat, 'echo x');
    expect(cwd(), copy);
  });

  test('a chat nobody opened has nothing to move', () async {
    final chat = await newChat();

    expect(await hub.moveTo(chat, copy), isTrue);
    expect(hub.opened(chat), isNull);
  });

  test('a chat with an agent session stays where it is', () async {
    final chat = await newChat();
    await hub.prompt(chat, 'echo x');

    expect(await hub.moveTo(chat, copy), isFalse);
    expect(hub.opened(chat)!.cwd, temp.path);
  });

  test('a chat whose first message is on its way stays where it is', () async {
    final chat = await newChat();
    await hub.session(chat);
    final sending = hub.prompt(chat, 'echo x');
    await Future<void>.delayed(Duration.zero);

    expect(await hub.moveTo(chat, copy), isFalse);
    await sending;
    expect(cwd(), temp.path);
  });
}
