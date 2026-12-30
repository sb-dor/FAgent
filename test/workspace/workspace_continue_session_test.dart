import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/agent_sessions/models/agent_session_list.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_project_group.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the menu of a project opens a session of the terminal as a chat', (tester) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dependencies = testDependencies(
      agentSessions: const AgentSessionList(
        sessions: <ListedSession>[
          (agentId: 'claude', session: AgentSession(id: 'a', title: 'Fix the cart')),
        ],
      ),
    );
    final project = (await tester.runAsync(
      () => dependencies.database
          .into(dependencies.database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/p', name: 'p')),
    ))!;
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);
    final state = WorkspaceConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget)));

    final header = find.byType(WorkspaceProjectHeader);
    tester.widget<WorkspaceProjectHeader>(header).onMenu(tester.getRect(header));
    await settle(tester);
    await tester.tap(find.text('Continue a session…'));
    await settle(tester);
    await tester.tap(find.text('Fix the cart'));
    await settle(tester);

    expect(state.dataController.projectId, project);
    expect(state.dataController.sessionId, isNotNull);
    expect(find.text('Fix the cart'), findsWidgets);
    expect(find.text('Continue a session'), findsNothing);
    await disposeTestApp(tester, dependencies);
  });
}
