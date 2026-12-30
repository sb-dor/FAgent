import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/prompt_sending/widgets/prompt_composer.dart';
import 'package:flutter_code_agent/sessions/models/chat_session.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_sidebar_order.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('neighbourOf', () {
    ChatSession chat(int id) => ChatSession(
      id: id,
      projectId: 1,
      agentId: 'claude',
      title: '$id',
      updatedAt: DateTime(2026),
    );
    final chats = <ChatSession>[chat(3), chat(1), chat(2)];

    test('goes on from the last chat to the first and back', () {
      expect(neighbourOf(chats, 3, step: 1)?.id, 1);
      expect(neighbourOf(chats, 2, step: 1)?.id, 3);
      expect(neighbourOf(chats, 3, step: -1)?.id, 2);
    });

    test('starts at an end when the open chat is not in the list', () {
      expect(neighbourOf(chats, null, step: 1)?.id, 3);
      expect(neighbourOf(chats, 9, step: -1)?.id, 2);
    });

    test('there is none when there is nothing to go to', () {
      expect(neighbourOf(const <ChatSession>[], 1, step: 1), isNull);
      expect(neighbourOf(<ChatSession>[chat(1)], 1, step: 1), isNull);
    });
  });

  group('⌃Tab', () {
    late Dependencies dependencies;
    late int shop;
    late int blog;
    late Map<String, int> chats;

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    WorkspaceConfigWidgetState scopeOf(WidgetTester tester) =>
        tester.state<WorkspaceConfigWidgetState>(find.byType(WorkspaceConfigWidget));

    /// The sidebar shows: blog (new, old), shop (cart).
    Future<void> pump(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(1280, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      dependencies = testDependencies();
      final database = dependencies.database;
      await tester.runAsync(() async {
        Future<int> project(String name) => database
            .into(database.projectsTable)
            .insert(ProjectsTableCompanion.insert(path: '/work/$name', name: name));
        Future<int> chat(int projectId, String title, int day) => database
            .into(database.sessionsTable)
            .insert(
              SessionsTableCompanion.insert(
                projectId: projectId,
                agentId: 'claude',
                title: Value<String>(title),
                updatedAt: Value<DateTime>(DateTime(2026, 12, day)),
              ),
            );
        shop = await project('shop');
        blog = await project('blog');
        chats = <String, int>{
          'cart': await chat(shop, 'cart', 10),
          'old': await chat(blog, 'old', 1),
          'new': await chat(blog, 'new', 20),
        };
      });
      await tester.pumpWidget(
        testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
      );
      await settle(tester);
    }

    Future<void> press(WidgetTester tester, {bool shift = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(tester);
    }

    testWidgets('walks the chats as the sidebar shows them, also from the message field', (
      tester,
    ) async {
      await pump(tester);
      final data = scopeOf(tester).dataController;
      scopeOf(tester).openChat(blog, chats['new']!);
      await settle(tester);
      final composer = find.descendant(
        of: find.byType(PromptComposer),
        matching: find.byType(EditableText),
      );
      await tester.tap(composer);
      await settle(tester);

      await press(tester);
      expect(data.sessionId, chats['old']);
      await press(tester);
      expect((data.projectId, data.sessionId), (shop, chats['cart']));
      await press(tester);
      expect((data.projectId, data.sessionId), (blog, chats['new']));
      await press(tester, shift: true);
      expect(data.sessionId, chats['cart']);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('leaves out the chats of a collapsed project', (tester) async {
      await pump(tester);
      final data = scopeOf(tester).dataController;
      scopeOf(tester).openChat(blog, chats['old']!);
      data.toggleCollapsed(shop);
      await settle(tester);

      await press(tester);
      expect(data.sessionId, chats['new']);
      await disposeTestApp(tester, dependencies);
    });
  });

  test('pinnedFirst puts the pinned chats first, the one pinned last at the top', () {
    ChatSession chat(int id, {int? pinned}) => ChatSession(
      id: id,
      projectId: 1,
      agentId: 'claude',
      title: '$id',
      updatedAt: DateTime(2026, 12, 30 - id),
      pinnedAt: pinned == null ? null : DateTime(2026, 12, pinned),
    );
    expect(
      pinnedFirst(<ChatSession>[chat(1), chat(2, pinned: 5), chat(3), chat(4, pinned: 9)])
          .map((chat) => chat.id),
      <int>[4, 2, 1, 3],
    );
  });

  test('sidebarChats keeps the order of the groups and of their chats', () {
    Project project(int id) => Project(id: id, path: '/$id', name: '$id', isFlutter: true);
    ChatSession chat(int id, int projectId, int day) => ChatSession(
      id: id,
      projectId: projectId,
      agentId: 'claude',
      title: '$id',
      updatedAt: DateTime(2026, 12, day),
    );
    final sessions = <ChatSession>[chat(1, 2, 20), chat(2, 1, 10), chat(3, 2, 5)];
    final projects = <Project>[project(1), project(2)];
    expect(sidebarChats(projects, sessions, collapsed: const <int>{}).map((chat) => chat.id), <int>[
      1,
      3,
      2,
    ]);
    expect(
      sidebarChats(projects, sessions, collapsed: const <int>{2}).map((chat) => chat.id),
      <int>[2],
    );
  });
}
