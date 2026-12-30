import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('a review is asked for in Changes, and its findings stand at the lines', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1600, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dependencies = testDependencies();
    final database = dependencies.database;

    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final (project, chat) = (await tester.runAsync(() async {
      final project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      final chat = await database
          .into(database.sessionsTable)
          .insert(
            SessionsTableCompanion.insert(
              projectId: project,
              agentId: 'claude',
              title: const Value<String>('chat'),
            ),
          );
      return (project, chat);
    }))!;
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle();
    final workspace = tester.state<WorkspaceConfigWidgetState>(find.byType(WorkspaceConfigWidget));
    workspace.settingsController.update((s) => s.copyWith(rightPaneVisible: true));
    workspace
      ..openChat(project, chat)
      ..dataController.selectPaneTab(RightPaneTab.changes);
    await settle();
    expect(find.text('Review'), findsNothing);

    await tester.runAsync(() async {
      final live = await dependencies.agentHub.session(chat);
      await live.store.addDurable(SessionEventOrigin.agent, 'tool_call', <String, Object?>{
        'params': <String, Object?>{
          'update': <String, Object?>{
            'toolCallId': 't1',
            'title': 'Edit a.dart',
            'kind': 'edit',
            'status': 'completed',
            'content': <Object?>[
              <String, Object?>{
                'type': 'diff',
                'path': '/tmp/a.dart',
                'oldText': 'a',
                'newText': 'b',
              },
            ],
          },
        },
      });
    });
    await settle();
    await tester.tap(find.text('Review'));
    await settle();
    final field = tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget)).textController;
    expect(field.text, contains('comment_on_change'));

    await tester.runAsync(
      () => dependencies.agentCommentsRepository.add(
        chat,
        path: 'a.dart',
        code: 'b',
        text: 'Breaks the build',
      ),
    );
    await settle();
    expect(find.text('Breaks the build'), findsOneWidget);
    expect(find.text('1 comment'), findsOneWidget);

    field.clear();
    await tester.tap(find.text('To the message'));
    await settle();
    expect(field.text, contains('Breaks the build'));
    expect(find.text('1 comment'), findsNothing);
    await disposeTestApp(tester, dependencies);
  });
}
