import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    // The feed refolds on a timer of the test's clock.
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Shows a new chat (no agent is started) and returns its runtime state.
  Future<LiveSession> show(WidgetTester tester) async {
    dependencies = testDependencies();
    final database = dependencies.database;
    final (projectId, chat) = (await tester.runAsync(() async {
      final projectId = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      final chat = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));
      return (projectId, chat);
    }))!;
    await tester.pumpWidget(
      testApp(
        dependencies: dependencies,
        withSettings: true,
        ChatConfigWidget(
          sessionId: chat,
          project: Project(
            id: projectId,
            path: '/tmp',
            name: 'p',
            isFlutter: false,
            trustedAt: DateTime(2026),
          ),
        ),
      ),
    );
    final live = (await tester.runAsync(() => dependencies.agentHub.session(chat)))!;
    await settle(tester);
    return live;
  }

  testWidgets('the message the agent suggests is in the field; Tab takes it', (tester) async {
    final live = await show(tester);
    live.suggestion.value = 'run the tests';
    await settle(tester);
    expect(find.text('run the tests'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'run the tests');
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('with the setting off it is not shown, also in a chat that is open', (tester) async {
    final live = await show(tester);
    live.suggestion.value = 'run the tests';
    await settle(tester);
    AppSettingsConfigInhWidget.of(tester.element(find.byType(ChatConfigWidget))).controller
        .update((settings) => settings.copyWith(promptSuggestions: false));
    await settle(tester);

    expect(find.text('run the tests'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    await disposeTestApp(tester, dependencies);
  });
}
