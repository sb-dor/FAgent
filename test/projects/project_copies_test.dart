import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/chat/controller/chat_queue_controller.dart';
import 'package:flutter_code_agent/project_trust/data/project_trust_repository.dart';
import 'package:flutter_code_agent/projects/controller/projects_controller.dart';
import 'package:flutter_code_agent/projects/data/projects_repository.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase database;
  late ProjectsRepositoryImpl repository;
  late int parent;
  late int copy;

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    repository = ProjectsRepositoryImpl(
      database: database,
      hub: AgentHub(database: database, environment: const ShellEnvironment(<String, String>{})),
      queuedChats: ChatQueueRegistry(create: (_) => throw UnimplementedError()),
    );
    parent = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: '/work/app', name: 'app'));
    copy = await database
        .into(database.projectsTable)
        .insert(
          ProjectsTableCompanion.insert(
            path: '/copies/app-1/1',
            name: 'app',
            parentId: Value<int?>(parent),
            branch: const Value<String?>('flarness/chat-1'),
            baseCommit: const Value<String?>('abc'),
          ),
        );
  });

  Future<Project> read(int id) async =>
      (await repository.watchProjects().first).singleWhere((project) => project.id == id);

  test('a copy names its project, branch and first commit', () async {
    final project = await read(copy);

    expect(project.isCopy, isTrue);
    expect(project.parentId, parent);
    expect(project.settingsId, parent);
    expect(project.branch, 'flarness/chat-1');
    expect(project.baseCommit, 'abc');
    expect((await read(parent)).isCopy, isFalse);
    expect((await read(parent)).settingsId, parent);
  });

  test('trust given in the copy or in the project counts for both', () async {
    final trust = ProjectTrustRepositoryImpl(database: database);
    expect((await read(copy)).isTrusted, isFalse);

    await trust.trust(copy);

    expect((await read(copy)).isTrusted, isTrue);
    expect((await read(parent)).isTrusted, isTrue);
  });

  test('the rules are offered once for both', () async {
    await repository.markRulesOffered(copy);

    expect((await read(copy)).rulesOffered, isTrue);
    expect((await read(parent)).rulesOffered, isTrue);
  });

  test('a removed project takes its copies and their chats with it', () async {
    await database
        .into(database.sessionsTable)
        .insert(SessionsTableCompanion.insert(projectId: copy, agentId: 'claude'));

    await repository.remove(parent);

    expect(await database.select(database.projectsTable).get(), isEmpty);
    expect(await database.select(database.sessionsTable).get(), isEmpty);
  });

  test('the state keeps the copies apart from the projects', () async {
    final controller = ProjectsController(repository: repository)..watch();
    addTearDown(controller.dispose);
    while (controller.state is! Projects$CompletedState) {
      await Future<void>.delayed(Duration.zero);
    }

    final state = controller.state as Projects$CompletedState;
    expect(<int>[for (final project in state.projects) project.id], <int>[parent]);
    expect(<int>[for (final project in state.copies) project.id], <int>[copy]);
    expect(controller.find(copy)?.branch, 'flarness/chat-1');
    expect(controller.find(parent)?.id, parent);
    expect(controller.find(99), isNull);
  });
}
