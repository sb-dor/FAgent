import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/widget/status.dart';
import 'package:flutter_code_agent/agents/models/agent_info.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_chat_tile.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_project_group.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_sidebar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_agents_repository.dart';
import '../support/memory_chat_fork_repository.dart';
import '../support/memory_system_notifications.dart';
import '../support/test_app.dart';

/// Lets drift's real-async work finish, then rebuilds.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pump(const Duration(milliseconds: 100));
}

WorkspaceConfigWidgetState scopeOf(WidgetTester tester) =>
    tester.state<WorkspaceConfigWidgetState>(find.byType(WorkspaceConfigWidget));

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;
  late AppDatabase database;

  setUp(() {
    dependencies = testDependencies();
    database = dependencies.database;
  });

  void useWindow(WidgetTester tester, double width, double height) {
    tester.view
      ..physicalSize = Size(width, height)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// Inserts a project and returns its id.
  Future<int> addProject(String name) => database
      .into(database.projectsTable)
      .insert(ProjectsTableCompanion.insert(path: '/work/$name', name: name));

  /// Inserts a chat updated [minutes] after midnight and returns its id.
  Future<int> addChat(int projectId, String title, {int minutes = 0, String? acpId}) => database
      .into(database.sessionsTable)
      .insert(
        SessionsTableCompanion.insert(
          projectId: projectId,
          agentId: 'claude',
          acpSessionId: Value<String?>(acpId),
          title: Value<String>(title),
          updatedAt: Value<DateTime>(DateTime(2026, 10, 28).add(Duration(minutes: minutes))),
        ),
      );

  Future<void> pumpSidebar(WidgetTester tester) async {
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);
    await tester.pumpAndSettle();
  }

  Future<void> pressWithMeta(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);
  }

  test('status tones follow the session status', () {
    const expected = <SessionStatus, AppStatusTone>{
      SessionStatus.cold: AppStatusTone.none,
      SessionStatus.starting: AppStatusTone.active,
      SessionStatus.loading: AppStatusTone.active,
      SessionStatus.creating: AppStatusTone.active,
      SessionStatus.forking: AppStatusTone.active,
      SessionStatus.idle: AppStatusTone.none,
      SessionStatus.running: AppStatusTone.active,
      SessionStatus.awaitingPermission: AppStatusTone.warn,
      SessionStatus.cancelling: AppStatusTone.active,
      SessionStatus.setupFailed: AppStatusTone.danger,
      SessionStatus.needsAuth: AppStatusTone.danger,
      SessionStatus.error: AppStatusTone.danger,
      SessionStatus.disposed: AppStatusTone.none,
    };
    expect(expected.keys.toSet(), SessionStatus.values.toSet());
    for (final entry in expected.entries) {
      expect(statusTone(entry.key), entry.value, reason: '${entry.key}');
    }
  });

  group('groups', () {
    testWidgets('chats are grouped under their projects', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final avera = await addProject('avera-hotel');
        final shop = await addProject('shop_app');
        await addChat(avera, 'Booking screen', minutes: 10);
        await addChat(avera, 'Stripe payment', minutes: 20);
        await addChat(shop, 'Dark theme', minutes: 5);
        await addChat(shop, 'Push notifications', minutes: 30);
      });
      await pumpSidebar(tester);

      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      // Groups: the project with the most recent chat first. Chats: most recent first.
      final order = <String>[
        'shop_app',
        'Push notifications',
        'Dark theme',
        'avera-hotel',
        'Stripe payment',
        'Booking screen',
      ];
      for (var i = 1; i < order.length; i++) {
        expect(
          top(order[i]),
          greaterThan(top(order[i - 1])),
          reason: '${order[i]} after ${order[i - 1]}',
        );
      }
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a project without chats still shows, with a hint', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final avera = await addProject('avera-hotel');
        await addChat(avera, 'Booking screen');
        await addProject('empty-one');
      });
      await pumpSidebar(tester);

      expect(find.text('empty-one'), findsOneWidget);
      expect(find.text('No chats yet'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('empty-one')).dy,
        greaterThan(tester.getTopLeft(find.text('Booking screen')).dy),
      );
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('collapsing a project hides its chats', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final avera = await addProject('avera-hotel');
        final shop = await addProject('shop_app');
        await addChat(avera, 'Booking screen');
        await addChat(shop, 'Dark theme');
      });
      await pumpSidebar(tester);
      expect(find.text('Booking screen'), findsOneWidget);

      await tester.tap(find.byTooltip('Collapse').first);
      await tester.pump();
      expect(find.text('Booking screen'), findsNothing);
      expect(find.text('Dark theme'), findsOneWidget);

      await tester.tap(find.byTooltip('Expand'));
      await tester.pump();
      expect(find.text('Booking screen'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets(r'a collapsed project stays collapsed after hiding the sidebar with ⌘\', (
      tester,
    ) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final avera = await addProject('avera-hotel');
        await addChat(avera, 'Booking screen');
      });
      await pumpSidebar(tester);

      await tester.tap(find.byTooltip('Collapse'));
      await tester.pump();
      expect(find.text('Booking screen'), findsNothing);

      await pressWithMeta(tester, LogicalKeyboardKey.backslash);
      expect(find.byType(WorkspaceSidebar), findsNothing);
      await pressWithMeta(tester, LogicalKeyboardKey.backslash);
      expect(find.byType(WorkspaceSidebar), findsOneWidget);

      expect(find.text('avera-hotel'), findsOneWidget);
      expect(find.text('Booking screen'), findsNothing);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('picking a chat selects it with its project', (tester) async {
      useWindow(tester, 1280, 800);
      late int shop;
      late int chat;
      await tester.runAsync(() async {
        final avera = await addProject('avera-hotel');
        shop = await addProject('shop_app');
        await addChat(avera, 'Booking screen');
        chat = await addChat(shop, 'Dark theme');
      });
      await pumpSidebar(tester);

      await tester.tap(find.text('Dark theme'));
      for (var i = 0; i < 5; i++) {
        await settle(tester);
      }
      expect(scopeOf(tester).dataController.projectId, shop);
      expect(scopeOf(tester).dataController.sessionId, chat);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('overflow', () {
    testWidgets('a long title ends with an ellipsis', (tester) async {
      useWindow(tester, 1280, 800);
      final longTitle = 'Refactor the booking flow ${'and then some more ' * 10}';
      final longName = 'a-very-long-project-name-${'x' * 80}';
      await tester.runAsync(() async {
        final project = await addProject(longName);
        await addChat(project, longTitle);
      });
      await pumpSidebar(tester);

      final chat = tester.renderObject<RenderParagraph>(find.text(longTitle));
      expect(chat.didExceedMaxLines, isTrue);
      final project = tester.renderObject<RenderParagraph>(find.text(longName));
      expect(project.didExceedMaxLines, isTrue);
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a hundred chats scroll without overflow', (tester) async {
      useWindow(tester, 900, 600);
      await tester.runAsync(() async {
        final project = await addProject('avera-hotel');
        for (var i = 1; i <= 100; i++) {
          await addChat(project, 'Chat $i', minutes: 1000 - i);
        }
      });
      await pumpSidebar(tester);
      expect(find.text('Chat 100'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Chat 100'),
        200,
        scrollable: find.descendant(
          of: find.byType(WorkspaceSidebar),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Chat 100'), findsOneWidget);
      // The footer stays put.
      expect(find.text('Settings'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('project menu', () {
    testWidgets('removing a project asks first and deletes its chats', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final avera = await addProject('avera-hotel');
        await addChat(avera, 'Booking screen');
      });
      await pumpSidebar(tester);

      await tester.tap(find.byTooltip('Project actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove…'));
      await tester.pumpAndSettle();
      expect(
        find.text('Remove avera-hotel? Its chats are deleted; files on disk stay.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('avera-hotel'), findsOneWidget);
      expect(find.text('Booking screen'), findsOneWidget);
      var counts = (await tester.runAsync(
        () async => (
          (await database.select(database.projectsTable).get()).length,
          (await database.select(database.sessionsTable).get()).length,
        ),
      ))!;
      expect(counts, (1, 1));

      await tester.tap(find.byTooltip('Project actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await settle(tester);
      await tester.pumpAndSettle();

      counts = (await tester.runAsync(
        () async => (
          (await database.select(database.projectsTable).get()).length,
          (await database.select(database.sessionsTable).get()).length,
        ),
      ))!;
      expect(counts, (0, 0));
      expect(find.text('avera-hotel'), findsNothing);
      expect(find.text('Booking screen'), findsNothing);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a project with a working agent is kept and the user is told why', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final avera = await addProject('avera-hotel');
        final chat = await addChat(avera, 'Booking screen');
        (await dependencies.agentHub.session(chat)).status.value = SessionStatus.running;
      });
      await pumpSidebar(tester);

      await tester.tap(find.byTooltip('Project actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.text("Stop the agent in this project's chats first."), findsOneWidget);
      expect(find.text('avera-hotel'), findsOneWidget);
      expect(find.text('Booking screen'), findsOneWidget);
      final counts = (await tester.runAsync(
        () async => (
          (await database.select(database.projectsTable).get()).length,
          (await database.select(database.sessionsTable).get()).length,
        ),
      ))!;
      expect(counts, (1, 1));
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('removing the selected project clears the selection', (tester) async {
      useWindow(tester, 1280, 800);
      late int avera;
      await tester.runAsync(() async {
        avera = await addProject('avera-hotel');
      });
      await pumpSidebar(tester);
      scopeOf(tester).dataController.selectProject(avera);
      await tester.pump();

      await tester.tap(find.byTooltip('Project actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(scopeOf(tester).dataController.projectId, isNull);
      expect(scopeOf(tester).dataController.sessionId, isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('Project settings opens the Skills screen', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() => addProject('avera-hotel'));
      await pumpSidebar(tester);

      await tester.tap(find.byTooltip('Project actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Project settings'));
      await tester.pumpAndSettle();
      expect(scopeOf(tester).dataController.view, WorkspaceView.skills);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('chat menu', () {
    Future<String?> titleOf(int id) async => (await (database.select(
      database.sessionsTable,
    )..where((s) => s.id.equals(id))).getSingleOrNull())?.title;

    Future<void> rightClick(WidgetTester tester, String title) async {
      await tester.tap(find.text(title), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
    }

    testWidgets('a right click on a chat offers Rename and Delete', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async => addChat(await addProject('avera-hotel'), 'Booking screen'));
      await pumpSidebar(tester);

      await rightClick(tester, 'Booking screen');

      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the ⋯ of a hovered chat opens the same menu', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async => addChat(await addProject('avera-hotel'), 'Booking screen'));
      await pumpSidebar(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(find.text('Booking screen')));
      await tester.pump();

      await tester.tap(find.byTooltip('Chat actions'));
      await tester.pumpAndSettle();

      expect(find.text('Rename'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('Fork copies the chat and opens the copy', (tester) async {
      useWindow(tester, 1280, 800);
      late int chat;
      await tester.runAsync(() async {
        chat = await addChat(await addProject('avera-hotel'), 'Booking screen', acpId: 's0');
      });
      await pumpSidebar(tester);
      await rightClick(tester, 'Booking screen');
      await tester.tap(find.text('Fork'));
      await settle(tester);
      await settle(tester);

      final forks = dependencies.chatForkRepository as MemoryChatForkRepository;
      expect(forks.forks, <(int, String)>[(chat, 'Booking screen (fork)')]);
      final open = scopeOf(tester).dataController.sessionId;
      expect(open, isNot(chat));
      expect(await tester.runAsync(() => titleOf(open!)), 'Booking screen (fork)');
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a copy that is ready while the user types is offered', (tester) async {
      useWindow(tester, 1280, 800);
      late int project;
      late int chat;
      await tester.runAsync(() async {
        project = await addProject('avera-hotel');
        chat = await addChat(project, 'Booking screen', acpId: 's0');
      });
      final gate = Completer<void>();
      (dependencies.chatForkRepository as MemoryChatForkRepository).gate = gate.future;
      await pumpSidebar(tester);
      scopeOf(tester).openChat(project, chat);
      await settle(tester);
      await rightClick(tester, 'Booking screen');
      await tester.tap(find.text('Fork'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'half a thought');
      gate.complete();
      await settle(tester);

      expect(scopeOf(tester).dataController.sessionId, chat);
      expect(find.text('half a thought'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Open'));
      await settle(tester);
      expect(scopeOf(tester).dataController.sessionId, isNot(chat));
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a fork that fails says why and opens nothing', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(
        () async => addChat(await addProject('avera-hotel'), 'Booking screen', acpId: 's0'),
      );
      (dependencies.chatForkRepository as MemoryChatForkRepository).error =
          const AgentBusyException();
      await pumpSidebar(tester);
      await rightClick(tester, 'Booking screen');
      await tester.tap(find.text('Fork'));
      await settle(tester);

      expect(find.text('The agent is still working in this chat. Stop it first.'), findsOneWidget);
      expect(scopeOf(tester).dataController.sessionId, isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('no Fork without a message, or for an agent that cannot', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final project = await addProject('avera-hotel');
        await addChat(project, 'Empty');
        final other = await addChat(project, 'Other agent', acpId: 's0');
        await (database.update(database.sessionsTable)..where((s) => s.id.equals(other))).write(
          const SessionsTableCompanion(agentId: Value<String>('gemini')),
        );
      });
      await pumpSidebar(tester);
      for (final title in <String>['Empty', 'Other agent']) {
        await rightClick(tester, title);
        expect(find.text('Rename'), findsOneWidget);
        expect(find.text('Fork'), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('Rename edits in place: Enter saves', (tester) async {
      useWindow(tester, 1280, 800);
      late int chat;
      await tester.runAsync(() async {
        chat = await addChat(await addProject('avera-hotel'), 'Booking screen');
      });
      await pumpSidebar(tester);

      await rightClick(tester, 'Booking screen');
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byType(WorkspaceSidebar),
        matching: find.byType(TextField),
      );
      expect(field, findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, 'Booking screen');

      await tester.enterText(field, 'Hotel booking');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      await tester.pumpAndSettle();

      expect(await tester.runAsync(() => titleOf(chat)), 'Hotel booking');
      expect(find.text('Hotel booking'), findsOneWidget);
      expect(field, findsNothing);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('Esc cancels a rename, and an empty name is ignored', (tester) async {
      useWindow(tester, 1280, 800);
      late int chat;
      await tester.runAsync(() async {
        chat = await addChat(await addProject('avera-hotel'), 'Booking screen');
      });
      await pumpSidebar(tester);
      final field = find.descendant(
        of: find.byType(WorkspaceSidebar),
        matching: find.byType(TextField),
      );

      await rightClick(tester, 'Booking screen');
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(field, 'Changed my mind');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(field, findsNothing);
      expect(await tester.runAsync(() => titleOf(chat)), 'Booking screen');

      await rightClick(tester, 'Booking screen');
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(field, '   ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(await tester.runAsync(() => titleOf(chat)), 'Booking screen');
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('Delete asks first: Cancel keeps the chat, Delete removes it', (tester) async {
      useWindow(tester, 1280, 800);
      late int chat;
      await tester.runAsync(() async {
        chat = await addChat(await addProject('avera-hotel'), 'Booking screen');
      });
      await pumpSidebar(tester);

      await rightClick(tester, 'Booking screen');
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(
        find.text('Delete the chat “Booking screen”? Its history is deleted.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => titleOf(chat)), 'Booking screen');

      await rightClick(tester, 'Booking screen');
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(await tester.runAsync(() => titleOf(chat)), isNull);
      expect(find.text('Booking screen'), findsNothing);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('deleting the open chat shows the pick-a-chat hint', (tester) async {
      useWindow(tester, 1280, 800);
      late int avera;
      late int chat;
      await tester.runAsync(() async {
        avera = await addProject('avera-hotel');
        chat = await addChat(avera, 'Booking screen');
      });
      await pumpSidebar(tester);
      scopeOf(tester).dataController
        ..selectProject(avera)
        ..selectSession(chat);
      await settle(tester);

      await rightClick(tester, 'Booking screen');
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(scopeOf(tester).dataController.sessionId, isNull);
      expect(scopeOf(tester).dataController.projectId, avera);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a chat whose agent works is kept and the user is told why', (tester) async {
      useWindow(tester, 1280, 800);
      late int chat;
      await tester.runAsync(() async {
        chat = await addChat(await addProject('avera-hotel'), 'Booking screen');
        (await dependencies.agentHub.session(chat)).status.value = SessionStatus.running;
      });
      await pumpSidebar(tester);

      await rightClick(tester, 'Booking screen');
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('The agent is still working in this chat. Stop it first.'), findsOneWidget);
      expect(await tester.runAsync(() => titleOf(chat)), 'Booking screen');
      await tester.runAsync(() async {
        (await dependencies.agentHub.session(chat)).status.value = SessionStatus.idle;
      });
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the menu and the rename field fit in Russian', (tester) async {
      useWindow(tester, 900, 600);
      await tester.runAsync(() async => addChat(await addProject('avera-hotel'), 'Бронирование'));
      await tester.pumpWidget(
        testApp(
          const WorkspaceConfigWidget(),
          dependencies: dependencies,
          withSettings: true,
          locale: const Locale('ru'),
        ),
      );
      await settle(tester);
      await tester.pumpAndSettle();

      await rightClick(tester, 'Бронирование');
      expect(find.text('Переименовать'), findsOneWidget);
      expect(find.text('Удалить'), findsOneWidget);
      await tester.tap(find.text('Переименовать'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('top and bottom', () {
    testWidgets('the Project menu offers the folder picker, the wizard and a coming soon clone', (
      tester,
    ) async {
      useWindow(tester, 1280, 800);
      await pumpSidebar(tester);

      await tester.tap(find.text('Project'));
      await tester.pumpAndSettle();
      expect(find.text('Open folder…'), findsOneWidget);

      await tester.tap(find.text('Clone from git…'));
      await tester.pumpAndSettle();
      expect(find.text('Coming later'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the footer opens Skills and Settings and names the default agent', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpSidebar(tester);
      expect(find.text('Claude Code'), findsOneWidget);
      expect(find.text('New chat'), findsOneWidget);
      expect(find.text('⌘N'), findsOneWidget);
      expect(find.text('Search'), findsOneWidget);
      expect(find.text('⌘K'), findsOneWidget);

      await tester.tap(find.text('Skills'));
      await tester.pump();
      expect(scopeOf(tester).dataController.view, WorkspaceView.skills);
      scopeOf(tester).dataController.backToChat();
      await tester.pump();

      await tester.tap(find.text('Settings'));
      await tester.pump();
      expect(scopeOf(tester).dataController.view, WorkspaceView.settings);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('new chat', () {
    Future<List<SessionRow>> sessions(WidgetTester tester) =>
        tester.runAsync(() => database.select(database.sessionsTable).get()).then((rows) => rows!);

    testWidgets("⌘N creates a chat in the selected chat's project", (tester) async {
      useWindow(tester, 1280, 800);
      late int avera;
      late int shop;
      late int chat;
      await tester.runAsync(() async {
        avera = await addProject('avera-hotel');
        shop = await addProject('shop_app');
        await addChat(avera, 'Booking screen');
        chat = await addChat(shop, 'Dark theme');
      });
      await pumpSidebar(tester);
      scopeOf(tester).dataController
        ..selectProject(avera)
        ..selectProject(shop)
        ..selectSession(chat);
      await tester.pump();

      await pressWithMeta(tester, LogicalKeyboardKey.keyN);
      await settle(tester);

      final rows = await sessions(tester);
      expect(rows.where((r) => r.projectId == shop), hasLength(2));
      expect(rows.where((r) => r.projectId == avera), hasLength(1));
      final created = rows.firstWhere((r) => r.projectId == shop && r.id != chat);
      expect(scopeOf(tester).dataController.sessionId, created.id);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('⌘N uses the default agent', (tester) async {
      useWindow(tester, 1280, 800);
      late int avera;
      await tester.runAsync(() async {
        avera = await addProject('avera-hotel');
      });
      await pumpSidebar(tester);
      AppSettingsConfigInhWidget.of(tester.element(find.byType(WorkspaceConfigWidget))).controller
          .update((current) => current.copyWith(defaultAgentId: 'codex'));
      await tester.pump();
      scopeOf(tester).dataController.selectProject(avera);
      await tester.pump();

      await pressWithMeta(tester, LogicalKeyboardKey.keyN);

      expect((await sessions(tester)).single.agentId, 'codex');
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('default pointing at a removed agent starts a Claude chat', (tester) async {
      useWindow(tester, 1280, 800);
      late int avera;
      await tester.runAsync(() async {
        avera = await addProject('avera-hotel');
      });
      await pumpSidebar(tester);
      AppSettingsConfigInhWidget.of(tester.element(find.byType(WorkspaceConfigWidget))).controller
          .update((current) => current.copyWith(defaultAgentId: 'custom:7'));
      await tester.pump();
      scopeOf(tester).dataController.selectProject(avera);
      await tester.pump();

      await pressWithMeta(tester, LogicalKeyboardKey.keyN);

      expect(tester.takeException(), isNull);
      expect((await sessions(tester)).single.agentId, 'claude');
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('default pointing at an agent that is not installed or failed starts Claude', (
      tester,
    ) async {
      useWindow(tester, 1280, 800);
      late int avera;
      await tester.runAsync(() async {
        avera = await addProject('avera-hotel');
      });
      final agents = dependencies.agentsRepository as MemoryAgentsRepository;
      await pumpSidebar(tester);
      AppSettingsConfigInhWidget.of(tester.element(find.byType(WorkspaceConfigWidget))).controller
          .update((current) => current.copyWith(defaultAgentId: 'codex'));
      scopeOf(tester).dataController.selectProject(avera);
      await tester.pump();

      agents.update(memoryCodexAgent.copyWith(status: AgentStatus.notInstalled));
      await pressWithMeta(tester, LogicalKeyboardKey.keyN);
      agents.update(memoryCodexAgent.copyWith(status: AgentStatus.failed));
      await pressWithMeta(tester, LogicalKeyboardKey.keyN);
      // A default that is still being checked is not known to be bad.
      agents.update(memoryCodexAgent.copyWith(status: AgentStatus.checking));
      await pressWithMeta(tester, LogicalKeyboardKey.keyN);

      expect((await sessions(tester)).map((s) => s.agentId), <String>['claude', 'claude', 'codex']);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a chat of another agent than Claude carries the agent name in the sidebar', (
      tester,
    ) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final project = await addProject('avera-hotel');
        await addChat(project, 'Claude chat', minutes: 1);
        await database
            .into(database.sessionsTable)
            .insert(
              SessionsTableCompanion.insert(
                projectId: project,
                agentId: 'codex',
                title: const Value<String>('Codex chat'),
                updatedAt: Value<DateTime>(DateTime(2026, 10, 28, 1)),
              ),
            );
      });
      await pumpSidebar(tester);

      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('chat-2')),
          matching: find.text('Codex'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('chat-1')),
          matching: find.text('Claude Code'),
        ),
        findsNothing,
      );
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('⌘N with projects but nothing selected starts a chat in the first group', (
      tester,
    ) async {
      useWindow(tester, 1280, 800);
      late int avera;
      late int shop;
      await tester.runAsync(() async {
        // The sidebar order: shop_app (the latest chat), avera-hotel (older), empty-one (no chats).
        avera = await addProject('avera-hotel');
        shop = await addProject('shop_app');
        await addProject('empty-one');
        await addChat(avera, 'Booking screen', minutes: 1);
        await addChat(shop, 'Dark theme', minutes: 9);
      });
      await pumpSidebar(tester);
      expect(scopeOf(tester).dataController.projectId, isNull);

      await pressWithMeta(tester, LogicalKeyboardKey.keyN);

      final rows = await sessions(tester);
      expect(rows.where((r) => r.projectId == shop), hasLength(2));
      expect(rows.where((r) => r.projectId == avera), hasLength(1));
      final created = rows.firstWhere((r) => r.projectId == shop && r.title != 'Dark theme');
      expect(scopeOf(tester).dataController.projectId, shop);
      expect(scopeOf(tester).dataController.sessionId, created.id);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the New chat button with nothing selected starts a chat too', (tester) async {
      useWindow(tester, 1280, 800);
      late int avera;
      await tester.runAsync(() async {
        avera = await addProject('avera-hotel');
      });
      await pumpSidebar(tester);

      await tester.tap(find.text('New chat'));
      await settle(tester);

      expect((await sessions(tester)).single.projectId, avera);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('⌘N without any project does nothing', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpSidebar(tester);

      await pressWithMeta(tester, LogicalKeyboardKey.keyN);
      expect(await sessions(tester), isEmpty);
      expect(scopeOf(tester).dataController.projectId, isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('⌘N on Settings starts a chat and returns to the chat screen', (tester) async {
      useWindow(tester, 1280, 800);
      late int avera;
      await tester.runAsync(() async {
        avera = await addProject('avera-hotel');
      });
      await pumpSidebar(tester);
      scopeOf(tester).dataController
        ..selectProject(avera)
        ..openView(WorkspaceView.settings);
      await tester.pump();

      await pressWithMeta(tester, LogicalKeyboardKey.keyN);

      final created = (await sessions(tester)).single;
      expect(scopeOf(tester).dataController.view, WorkspaceView.chat);
      expect(scopeOf(tester).dataController.sessionId, created.id);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the New chat button of a group creates a chat in that project', (tester) async {
      useWindow(tester, 1280, 800);
      late int avera;
      await tester.runAsync(() async {
        avera = await addProject('avera-hotel');
      });
      await pumpSidebar(tester);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('avera-hotel')));
      await tester.pump();
      await tester.tap(find.byTooltip('New chat'));
      await settle(tester);

      final rows = await sessions(tester);
      expect(rows.single.projectId, avera);
      expect(scopeOf(tester).dataController.projectId, avera);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('the archive', () {
    Future<void> menu(WidgetTester tester, Finder target, String item, {int? buttons}) async {
      await tester.tap(target, buttons: buttons ?? kSecondaryButton);
      await settle(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await settle(tester);
      await tester.pumpAndSettle();
    }

    Future<void> project(WidgetTester tester, String item) =>
        menu(tester, find.byTooltip('Project actions'), item, buttons: kPrimaryButton);

    Finder tile(String title) =>
        find.descendant(of: find.byType(WorkspaceChatTile), matching: find.text(title));

    Future<(int, int)> pumpTwo(WidgetTester tester) async {
      useWindow(tester, 1280, 800);
      final ids = (await tester.runAsync(() async {
        final shop = await addProject('shop');
        return (await addChat(shop, 'Cart', minutes: 2), await addChat(shop, 'Menu', minutes: 1));
      }))!;
      await pumpSidebar(tester);
      return ids;
    }

    testWidgets('takes a chat out of the list, and shows it when asked', (tester) async {
      final (cart, _) = await pumpTwo(tester);
      scopeOf(tester).openChat(1, cart);
      await settle(tester);

      await menu(tester, tile('Cart'), 'Archive');
      expect(tile('Cart'), findsNothing);
      expect(tile('Menu'), findsOneWidget);
      expect(scopeOf(tester).dataController.sessionId, isNull);
      expect(scopeOf(tester).dataController.projectId, 1);

      await project(tester, 'Show archived chats');
      expect(tile('Cart'), findsOneWidget);

      await project(tester, 'Hide archived chats');
      expect(tile('Cart'), findsNothing);

      await project(tester, 'Show archived chats');
      await menu(tester, tile('Cart'), 'Unarchive');
      await tester.tapAt(const Offset(900, 400));
      await settle(tester);
      expect(tile('Cart'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the menu of a project without archived chats does not offer them', (tester) async {
      await pumpTwo(tester);
      await tester.tap(find.byTooltip('Project actions'));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.text('Project settings'), findsOneWidget);
      expect(find.text('Show archived chats'), findsNothing);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('an archived chat that is open is in the list', (tester) async {
      final (cart, menuChat) = await pumpTwo(tester);
      await menu(tester, tile('Cart'), 'Archive');
      scopeOf(tester).openChat(1, cart);
      await settle(tester);
      expect(tile('Cart'), findsOneWidget);

      scopeOf(tester).openChat(1, menuChat);
      await settle(tester);
      expect(tile('Cart'), findsNothing);
      // ⌃Tab goes through what is listed.
      scopeOf(tester).openNeighbourChat(1);
      await settle(tester);
      expect(scopeOf(tester).dataController.sessionId, menuChat);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('news', () {
    Finder tile(String title) =>
        find.ancestor(of: find.text(title), matching: find.byType(WorkspaceChatTile));
    AppStatusTone dot(WidgetTester tester, Finder of) =>
        tester.widget<StatusDot>(find.descendant(of: of, matching: find.byType(StatusDot))).tone;
    Future<void> choose(WidgetTester tester, String title, String item) async {
      await tester.tap(find.text(title), buttons: kSecondaryButton);
      await settle(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await settle(tester);
      await tester.pumpAndSettle();
    }

    testWidgets('a chat with news has a mark until it is opened', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final shop = await addProject('shop');
        final cart = await addChat(shop, 'Cart', minutes: 2);
        await addChat(shop, 'Menu', minutes: 1);
        await (database.update(database.sessionsTable)..where((s) => s.id.equals(cart))).write(
          SessionsTableCompanion(unreadAt: Value<DateTime?>(DateTime(2026))),
        );
      });
      await pumpSidebar(tester);
      expect(dot(tester, tile('Cart')), AppStatusTone.ok);
      expect(dot(tester, tile('Menu')), AppStatusTone.none);
      expect(find.bySemanticsLabel(RegExp('New messages')), findsOneWidget);

      await tester.tap(find.text('Cart'));
      await settle(tester);
      await settle(tester);
      expect(dot(tester, tile('Cart')), AppStatusTone.none);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('are counted on the icon in the Dock while another app is in front', (
      tester,
    ) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final cart = await addChat(await addProject('shop'), 'Cart');
        await (database.update(database.sessionsTable)..where((s) => s.id.equals(cart))).write(
          SessionsTableCompanion(unreadAt: Value<DateTime?>(DateTime(2026))),
        );
      });
      await pumpSidebar(tester);
      final badges = (dependencies.systemNotifications as MemorySystemNotifications).badges;
      expect(badges, isEmpty);

      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await settle(tester);
      expect(badges, <int>[1]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(badges, <int>[1, 0]);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the user marks a chat to come back to', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final shop = await addProject('shop');
        await addChat(shop, 'Cart');
      });
      await pumpSidebar(tester);
      await choose(tester, 'Cart', 'Mark as unread');
      expect(dot(tester, tile('Cart')), AppStatusTone.ok);

      // A collapsed project says it for its chats.
      await tester.tap(find.byTooltip('Collapse'));
      await tester.pumpAndSettle();
      expect(tile('Cart'), findsNothing);
      expect(
        find.descendant(of: find.byType(WorkspaceProjectHeader), matching: find.byType(StatusDot)),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Expand'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(WorkspaceProjectHeader), matching: find.byType(StatusDot)),
        findsNothing,
      );

      await choose(tester, 'Cart', 'Mark as read');
      expect(dot(tester, tile('Cart')), AppStatusTone.none);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a pinned chat stands above the others until it is let go', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final shop = await addProject('shop');
        final cart = await addChat(shop, 'Cart');
        final menu = await addChat(shop, 'Menu');
        for (final (id, day) in <(int, int)>[(cart, 1), (menu, 2)]) {
          await (database.update(database.sessionsTable)..where((s) => s.id.equals(id))).write(
            SessionsTableCompanion(updatedAt: Value<DateTime>(DateTime(2026, 12, day))),
          );
        }
      });
      await pumpSidebar(tester);
      double top(String title) => tester.getTopLeft(tile(title)).dy;
      expect(top('Menu'), lessThan(top('Cart')));

      await choose(tester, 'Cart', 'Pin');
      expect(top('Cart'), lessThan(top('Menu')));
      expect(
        find.descendant(of: tile('Cart'), matching: find.byIcon(Icons.push_pin_outlined)),
        findsOneWidget,
      );

      await choose(tester, 'Cart', 'Unpin');
      expect(top('Menu'), lessThan(top('Cart')));
      expect(find.byIcon(Icons.push_pin_outlined), findsNothing);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('a chat as Markdown', () {
    const page = '# Cart\n\n## You\n\nFix lib/a.dart\n';

    Future<void> pumpChat(WidgetTester tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async {
        final chat = await addChat(await addProject('shop'), 'Cart', acpId: 'a1');
        await database
            .into(database.sessionEventsTable)
            .insert(
              SessionEventsTableCompanion.insert(
                sessionId: chat,
                seq: 0,
                origin: 'user',
                kind: 'prompt',
                payload: '{"prompt":[{"type":"text","text":"Fix /work/shop/lib/a.dart"}]}',
              ),
            );
      });
      await pumpSidebar(tester);
    }

    Future<void> choose(WidgetTester tester, String item) async {
      await tester.tap(find.text('Cart'), buttons: kSecondaryButton);
      await settle(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await settle(tester);
      await settle(tester);
      await tester.pumpAndSettle();
    }

    testWidgets('is copied', (tester) async {
      final copied = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
          }
          return null;
        });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await pumpChat(tester);

      await choose(tester, 'Copy as Markdown');
      expect(copied, <String>[page]);
      expect(find.text('Chat copied'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('gives the command that goes on with it in a terminal', (tester) async {
      final copied = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
          }
          return null;
        });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await pumpChat(tester);

      await choose(tester, 'Copy the command for the terminal');
      expect(copied, <Matcher>[matches(r'^cd \S+ && claude --resume \S+$')]);
      expect(find.textContaining('Command copied'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('is saved where the user says, or nowhere', (tester) async {
      final folder = Directory.systemTemp.createTempSync('chat_markdown_test');
      addTearDown(() => folder.deleteSync(recursive: true));
      final asked = <String>[];
      await pumpChat(tester);

      scopeOf(tester).pickSavePath = (name) async {
        asked.add(name);
        return null;
      };
      await choose(tester, 'Save as Markdown…');
      expect(asked, <String>['Cart.md']);
      expect(folder.listSync(), isEmpty);

      scopeOf(tester).pickSavePath = (name) async => '${folder.path}/$name';
      await choose(tester, 'Save as Markdown…');
      // The journal and the file are read and written outside of the test's clock.
      for (var i = 0; i < 20 && find.text('Show in Finder').evaluate().isEmpty; i++) {
        await settle(tester);
      }
      expect(File('${folder.path}/Cart.md').readAsStringSync(), page);
      expect(find.text('Show in Finder'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('is not offered for a chat without a message', (tester) async {
      useWindow(tester, 1280, 800);
      await tester.runAsync(() async => addChat(await addProject('shop'), 'Cart'));
      await pumpSidebar(tester);
      await tester.tap(find.text('Cart'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Copy as Markdown'), findsNothing);
      expect(find.text('Copy the command for the terminal'), findsNothing);
      await disposeTestApp(tester, dependencies);
    });
  });
}
