import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/chat_export/controller/chat_export_controller.dart';
import 'package:flutter_code_agent/chat_export/data/chat_export_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/until.dart';

void main() {
  late AppDatabase database;
  late AgentHub hub;
  late ChatExportRepositoryImpl repository;
  late Directory temp;
  late int chat;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('chat_export_test');
    database = AppDatabase(NativeDatabase.memory());
    hub = AgentHub(
      database: database,
      environment: const ShellEnvironment(<String, String>{}),
      agents: const <String, AgentDefinition>{},
    );
    repository = ChatExportRepositoryImpl(database: database, hub: hub, home: '/Users/ann');
    final project = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: '/Users/ann/shop', name: 'shop'));
    chat = await database
        .into(database.sessionsTable)
        .insert(
          SessionsTableCompanion.insert(
            projectId: project,
            agentId: 'claude',
            title: const Value<String>('Cart'),
          ),
        );
    await database
        .into(database.sessionEventsTable)
        .insert(
          SessionEventsTableCompanion.insert(
            sessionId: chat,
            seq: 0,
            origin: 'user',
            kind: 'prompt',
            payload: '{"prompt":[{"type":"text","text":"Fix /Users/ann/shop/lib/a.dart"}]}',
          ),
        );
  });

  tearDown(() async {
    await hub.dispose();
    await database.close();
    temp.deleteSync(recursive: true);
  });

  const page = '# Cart\n\n## You\n\nFix lib/a.dart\n';
  const names = ExportNames(user: 'You', agent: 'Claude', untitled: 'New chat');

  test('reads a chat that is not open, without opening it', () async {
    expect(await repository.markdown(chat, names), page);
    expect(hub.opened(chat), isNull);
  });

  test('reads the open chat, and one without a name', () async {
    await hub.session(chat);
    expect(await repository.markdown(chat, names), page);
    await database
        .update(database.sessionsTable)
        .write(const SessionsTableCompanion(title: Value<String>('')));
    expect(await repository.markdown(chat, names), startsWith('# New chat\n'));
  });

  test('the controller gives the text to copy, saves it, and tells a failure', () async {
    final controller = ChatExportController(repository: repository);
    addTearDown(controller.dispose);
    controller.copy(chat, names);
    await until(() => controller.state is ChatExport$ReadyState);
    expect((controller.state as ChatExport$ReadyState).markdown, page);

    final path = p.join(temp.path, 'Cart.md');
    controller.save(chat, names, path);
    await until(() => controller.state is ChatExport$SavedState);
    expect((controller.state as ChatExport$SavedState).path, path);
    expect(File(path).readAsStringSync(), page);

    controller.save(chat, names, p.join(temp.path, 'none', 'Cart.md'));
    await until(() => controller.state is ChatExport$ErrorState);
  });
}
