import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat_notifications/widgets/chat_notifications_listener.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_system_notifications.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;
  late MemorySystemNotifications notifications;
  late int project;
  late int chat;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> prepare(WidgetTester tester) async {
    useDesktopView(tester);
    notifications = MemorySystemNotifications();
    dependencies = testDependencies(systemNotifications: notifications);
    final database = dependencies.database;
    await tester.runAsync(() async {
      project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      chat = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: project, agentId: 'claude'));
    });
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
  }

  /// The agent of [chat] asks a question, as the hub does it.
  Future<void> ask(WidgetTester tester) async {
    await tester.runAsync(() async {
      final hub = dependencies.agentHub;
      final live = await hub.session(chat);
      hub.permissions.wait('claude#1#1', sessionId: chat).ignore();
      await live.store.addDurable(
        SessionEventOrigin.agent,
        SessionEventKind.questionRequest,
        const <String, Object?>{
          'requestId': 'claude#1#1',
          'params': <String, Object?>{
            'mode': 'form',
            'message': '\nWhich one?\nTake your time.',
            'requestedSchema': <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'q': <String, Object?>{'type': 'string'},
              },
            },
          },
        },
      );
      for (final status in <SessionStatus>[
        SessionStatus.starting,
        SessionStatus.creating,
        SessionStatus.idle,
        SessionStatus.running,
        SessionStatus.awaitingPermission,
      ]) {
        hub.debugMove(live, status);
      }
    });
    await settle(tester);
  }

  Future<void> pumpListener(WidgetTester tester, {bool enabled = true}) => tester.pumpWidget(
    testApp(
      ChatNotificationsListener(
        isEnabled: () => enabled,
        onOpenChat: (_, _) {},
        child: const SizedBox(),
      ),
      dependencies: dependencies,
    ),
  );

  testWidgets('a question in the background is shown with its first line', (tester) async {
    await prepare(tester);
    await pumpListener(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await ask(tester);

    expect(notifications.shown, <Object>[
      (chatId: chat, title: 'New chat', body: 'Which one?', sound: true),
    ]);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('nothing is shown in front, or with the setting off', (tester) async {
    await prepare(tester);
    await pumpListener(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await ask(tester);
    expect(notifications.shown, isEmpty);
    await disposeTestApp(tester, dependencies);

    await prepare(tester);
    await pumpListener(tester, enabled: false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await ask(tester);
    expect(notifications.shown, isEmpty);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a click opens the chat from Settings; one of a deleted chat does nothing', (
    tester,
  ) async {
    await prepare(tester);
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);
    final data = WorkspaceConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget)))
        .dataController;
    void openSettings() => data.openView(WorkspaceView.settings, section: 'general');
    openSettings();
    await settle(tester);

    notifications.click(chat + 1);
    await settle(tester);
    expect(data.view, WorkspaceView.settings);

    notifications.click(chat);
    await settle(tester);
    expect(data.view, WorkspaceView.chat);
    expect(data.sessionId, chat);

    // Where only the code is shown, the chat comes beside it.
    final scope = WorkspaceConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget)))
      ..setCodeMode(CodeViewMode.code);
    await settle(tester);
    expect(scope.codeWorkspace?.tabs.mode, CodeViewMode.code);
    notifications.click(chat);
    await settle(tester);
    expect(scope.codeWorkspace?.tabs.mode, CodeViewMode.both);
    await disposeTestApp(tester, dependencies);
  });
}
