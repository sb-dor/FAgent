import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/project_creation/controller/project_creation_controller.dart';
import 'package:flutter_code_agent/project_creation/models/creation_step.dart';
import 'package:flutter_code_agent/project_creation/widgets/add_member_dialog.dart';
import 'package:flutter_code_agent/project_creation/widgets/new_project_dialog.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_project_creation_repository.dart';
import '../support/memory_project_opening_repository.dart';
import '../support/test_app.dart';

const _step = Duration(milliseconds: 10);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;
  late MemoryProjectCreationRepository memory;
  late MemoryProjectOpeningRepository opening;
  late int otherProjectId;
  late int createdProjectId;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> elapse(WidgetTester tester, Duration duration) async {
    for (var left = duration; left > Duration.zero; left -= const Duration(milliseconds: 50)) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpShell(WidgetTester tester) async {
    useDesktopView(tester);
    memory = MemoryProjectCreationRepository(step: _step);
    opening = MemoryProjectOpeningRepository();
    dependencies = testDependencies(
      projectCreationRepository: memory,
      projectOpeningRepository: opening,
    );
    await tester.runAsync(() async {
      final database = dependencies.database;
      otherProjectId = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/other', name: 'other'));
      // The controller adds the created project through the opening repository; the test stands in
      // for the row it writes.
      createdProjectId = await database
          .into(database.projectsTable)
          .insert(
            ProjectsTableCompanion.insert(path: '/work/avera_booking', name: 'avera_booking'),
          );
    });
    opening.projectId = createdProjectId;
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);
    await tester.pumpAndSettle();
  }

  WorkspaceConfigWidgetState workspaceOf(WidgetTester tester) =>
      WorkspaceConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget)));

  /// Creates `avera_booking` through the wizard and waits until it has finished.
  Future<void> createProject(
    WidgetTester tester, {
    required bool openChat,
    bool board = false,
  }) async {
    await tester.tap(find.text('Project'));
    await elapse(tester, const Duration(milliseconds: 300));
    await tester.tap(find.text('New Flutter project…'));
    await elapse(tester, const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const ValueKey<String>('new-project-name')), 'avera_booking');
    await tester.pumpAndSettle();
    if (!openChat) {
      // The project type sits above the fields: the switches start below the fold.
      await tester.ensureVisible(find.byKey(const ValueKey<String>('new-project-chat')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('new-project-chat')));
      await tester.pump();
    }
    if (board) {
      await tester.ensureVisible(find.byKey(const ValueKey<String>('new-project-board')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('new-project-board')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const ValueKey<String>('new-project-create')));
    await tester.pump();
    await elapse(tester, const Duration(seconds: 2));
    expect(find.byKey(const ValueKey<String>('creation-open-project')), findsOneWidget);
  }

  String composerText(WidgetTester tester) =>
      tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget)).textController.text;

  Future<int> chatCount(WidgetTester tester, int projectId) => tester
      .runAsync(() async {
        final database = dependencies.database;
        final rows = await (database.select(
          database.sessionsTable,
        )..where((table) => table.projectId.equals(projectId))).get();
        return rows.length;
      })
      .then((count) => count!);

  Future<String> chatAgent(WidgetTester tester, int projectId) => tester
      .runAsync(() {
        final database = dependencies.database;
        return (database.select(
          database.sessionsTable,
        )..where((table) => table.projectId.equals(projectId))).getSingle();
      })
      .then((chat) => chat!.agentId);

  testWidgets('open project with chat starts a chat', (tester) async {
    await pumpShell(tester);
    final data = workspaceOf(tester).dataController..selectProject(otherProjectId);
    await tester.pump();
    await createProject(tester, openChat: true);

    await tester.tap(find.byKey(const ValueKey<String>('creation-open-project')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      await settle(tester);
    }

    expect(find.byType(NewProjectDialog), findsNothing);
    expect(workspaceOf(tester).projectCreation.state, isA<ProjectCreation$IdleState>());
    expect(data.projectId, createdProjectId);
    expect(data.sessionId, isNotNull);
    expect(await chatCount(tester, createdProjectId), 1);
    expect(await chatCount(tester, otherProjectId), 0);
    expect(composerText(tester), isEmpty);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('with a board the request for it waits in the new chat, not sent', (tester) async {
    await pumpShell(tester);
    AppSettingsConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget))).controller
        .update((settings) => settings.copyWith(defaultAgentId: 'codex'));
    await settle(tester);
    await createProject(tester, openChat: true, board: true);
    const command =
        'claude mcp add --transport http --scope user notion https://mcp.notion.com/mcp';
    expect(find.text(command), findsOneWidget);
    expect(find.text('claude mcp login notion'), findsOneWidget);
    expect(find.textContaining('ready in the new chat'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey<String>('creation-open-project')));
    await tester.tap(find.byKey(const ValueKey<String>('creation-open-project')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      await settle(tester);
    }

    expect(composerText(tester), startsWith('Read docs/notion.md and docs/team.md'));
    // The roles and the connection to Notion are those of Claude Code, whatever the default agent.
    expect(await chatAgent(tester, createdProjectId), 'claude');
    final events = await tester.runAsync(
      () => dependencies.database.select(dependencies.database.sessionEventsTable).get(),
    );
    expect(events, isEmpty);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a failed first commit still tells how to connect Notion', (tester) async {
    await pumpShell(tester);
    memory.failAt = CreationStepKind.firstCommit;
    await createProject(tester, openChat: true, board: true);

    expect(find.text('claude mcp login notion'), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a creation that failed before the rules has no board to build', (tester) async {
    await pumpShell(tester);
    memory.failAt = CreationStepKind.analyze;
    await createProject(tester, openChat: true, board: true);
    expect(find.text('claude mcp login notion'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('creation-open-project')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      await settle(tester);
    }

    expect(composerText(tester), isEmpty);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('without a chat the user is told what to ask for', (tester) async {
    await pumpShell(tester);
    await createProject(tester, openChat: false, board: true);

    expect(find.textContaining('ready in the new chat'), findsNothing);
    expect(find.textContaining('build the board from docs/notion.md'), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('open project from the Add to project dialog opens the created project', (
    tester,
  ) async {
    await pumpShell(tester);
    final workspace = workspaceOf(tester);
    final data = workspace.dataController..selectProject(otherProjectId);
    await tester.pump();
    await createProject(tester, openChat: true);
    // Minimize the finished New project run, then open Add to project: it shows the same run.
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(NewProjectDialog), findsNothing);
    workspace
        .openAddMember(Project(id: otherProjectId, path: '/other', name: 'other', isFlutter: true))
        .ignore();
    await tester.pumpAndSettle();
    expect(find.byType(AddMemberDialog), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('creation-open-project')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      await settle(tester);
    }

    expect(find.byType(AddMemberDialog), findsNothing);
    expect(workspace.projectCreation.state, isA<ProjectCreation$IdleState>());
    expect(data.projectId, createdProjectId);
    expect(await chatCount(tester, createdProjectId), 1);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('open project without chat only selects it', (tester) async {
    await pumpShell(tester);
    final data = workspaceOf(tester).dataController..selectProject(otherProjectId);
    await tester.pump();
    await createProject(tester, openChat: false);

    await tester.tap(find.byKey(const ValueKey<String>('creation-open-project')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      await settle(tester);
    }

    expect(find.byType(NewProjectDialog), findsNothing);
    expect(workspaceOf(tester).projectCreation.state, isA<ProjectCreation$IdleState>());
    expect(data.projectId, createdProjectId);
    expect(await chatCount(tester, createdProjectId), 0);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('open project leaves Settings for the chat view', (tester) async {
    await pumpShell(tester);
    final data = workspaceOf(tester).dataController;
    await createProject(tester, openChat: false);
    data.openView(WorkspaceView.settings);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('creation-open-project')));
    await tester.pumpAndSettle();

    expect(data.view, WorkspaceView.chat);
    expect(data.projectId, createdProjectId);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('close leaves the selection alone', (tester) async {
    await pumpShell(tester);
    final data = workspaceOf(tester).dataController..selectProject(otherProjectId);
    await tester.pump();
    await createProject(tester, openChat: true);

    await tester.tap(find.byKey(const ValueKey<String>('creation-close')));
    await tester.pumpAndSettle();

    expect(find.byType(NewProjectDialog), findsNothing);
    expect(workspaceOf(tester).projectCreation.state, isA<ProjectCreation$IdleState>());
    expect(data.projectId, otherProjectId);
    expect(await chatCount(tester, createdProjectId), 0);
    await disposeTestApp(tester, dependencies);
  });
}
