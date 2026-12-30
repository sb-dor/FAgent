import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/side_chat/widgets/side_chat_panel.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_chat_tile.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_chat_fork_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;
  late AppDatabase database;
  late int project;
  late int cart;
  late int menu;

  setUp(() {
    dependencies = testDependencies();
    database = dependencies.database;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  WorkspaceConfigWidgetState scopeOf(WidgetTester tester) =>
      tester.state<WorkspaceConfigWidgetState>(find.byType(WorkspaceConfigWidget));

  Future<int> addChat(String title, {String? acpId}) => database
      .into(database.sessionsTable)
      .insert(
        SessionsTableCompanion.insert(
          projectId: project,
          agentId: 'claude',
          acpSessionId: Value<String?>(acpId),
          title: Value<String>(title),
        ),
      );

  Future<void> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/work/shop', name: 'shop'));
      cart = await addChat('Cart', acpId: 'a1');
      menu = await addChat('Menu');
    });
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);
    scopeOf(tester).openChat(project, cart);
    await settle(tester);
  }

  Future<void> press(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.sendKeyEvent(LogicalKeyboardKey.semicolon);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);
  }

  Future<List<SessionRow>> rows(WidgetTester tester) async =>
      (await tester.runAsync(() => database.select(database.sessionsTable).get()))!;

  int? shownBeside(WidgetTester tester) {
    final chat = find.descendant(
      of: find.byType(SideChatPanel),
      matching: find.byType(ChatConfigWidget),
    );
    return chat.evaluate().isEmpty ? null : tester.widget<ChatConfigWidget>(chat).sessionId;
  }

  testWidgets('⌘; opens a copy beside the chat, and closes and deletes it', (tester) async {
    await pump(tester);
    await press(tester);

    final side = (await rows(tester)).singleWhere((row) => row.sideOf == cart);
    expect(shownBeside(tester), side.id);
    expect(side.title, 'Cart (side question)');
    // The chat stays the open one, and the sidebar knows nothing of the copy.
    expect(scopeOf(tester).dataController.sessionId, cart);
    expect(find.byType(WorkspaceChatTile), findsNWidgets(2));

    await press(tester);
    expect(find.byType(SideChatPanel), findsNothing);
    expect(await rows(tester), hasLength(2));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('⌘; over the code shows the chat with its side question again', (tester) async {
    await pump(tester);
    await press(tester);
    final side = shownBeside(tester);
    final tabs = scopeOf(tester).codeWorkspace!.tabs..setMode(CodeViewMode.code);
    await settle(tester);

    await press(tester);
    expect(tabs.mode, isNot(CodeViewMode.code));
    expect(shownBeside(tester), side);
    expect(await rows(tester), hasLength(3));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('it stays beside its own chat', (tester) async {
    await pump(tester);
    await press(tester);
    final side = shownBeside(tester);

    scopeOf(tester).openChat(project, menu);
    await settle(tester);
    expect(find.byType(SideChatPanel), findsNothing);

    scopeOf(tester).openChat(project, cart);
    await settle(tester);
    expect(shownBeside(tester), side);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('kept, it is a chat of the sidebar and open', (tester) async {
    await pump(tester);
    await press(tester);
    final side = shownBeside(tester);

    await tester.tap(find.text('Keep as a chat'));
    await settle(tester);
    expect(find.byType(SideChatPanel), findsNothing);
    expect(scopeOf(tester).dataController.sessionId, side);
    expect(find.byType(WorkspaceChatTile), findsNWidgets(3));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a chat without a message has none, and the user learns why', (tester) async {
    await pump(tester);
    scopeOf(tester).openChat(project, menu);
    await settle(tester);
    await press(tester);
    expect(find.byType(SideChatPanel), findsNothing);
    expect(find.textContaining('A side question needs'), findsOneWidget);
    expect((dependencies.chatForkRepository as MemoryChatForkRepository).forks, isEmpty);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a copy that fails says why', (tester) async {
    (dependencies.chatForkRepository as MemoryChatForkRepository).error =
        const AgentBusyException();
    await pump(tester);
    await press(tester);
    expect(find.byType(SideChatPanel), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });
}
