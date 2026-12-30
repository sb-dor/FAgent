import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/widget/app_menu.dart';
import 'package:flutter_code_agent/app_settings/controller/app_settings_controller.dart';
import 'package:flutter_code_agent/app_settings/data/app_settings_repository.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/prompt_sending/widgets/prompt_composer.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_chat_area.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_page_scaffold.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_right_pane.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_sidebar.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void useWindow(WidgetTester tester, double width, double height) {
  tester.view
    ..physicalSize = Size(width, height)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Lets drift's real-async work finish, then rebuilds.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pump(const Duration(milliseconds: 100));
}

WorkspaceDataController dataOf(WidgetTester tester) =>
    WorkspaceConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget))).dataController;

AppSettingsController settingsOf(WidgetTester tester) =>
    AppSettingsConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget))).controller;

Future<void> pressWithMeta(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
  await settle(tester);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;

  setUp(() => dependencies = testDependencies());

  Future<void> pumpShell(WidgetTester tester, {AppSettings? stored, bool withChat = false}) async {
    await tester.runAsync(() async {
      if (stored != null) {
        await AppSettingsRepositoryImpl(database: dependencies.database).update(stored);
      }
      if (withChat) {
        final database = dependencies.database;
        final project = await database
            .into(database.projectsTable)
            .insert(ProjectsTableCompanion.insert(path: '/work/avera-hotel', name: 'avera-hotel'));
        await database
            .into(database.sessionsTable)
            .insert(
              SessionsTableCompanion.insert(
                projectId: project,
                agentId: 'claude',
                title: const Value<String>('Add a booking screen'),
              ),
            );
      }
    });
    addTearDown(() => disposeTestApp(tester, dependencies));
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);
    await tester.pumpAndSettle();
  }

  /// Opens the seeded chat (which selects its project); the composer's cursor never settles, so
  /// pump by hand.
  Future<void> openChat(WidgetTester tester) async {
    await tester.tap(find.text('Add a booking screen'));
    for (var i = 0; i < 5; i++) {
      await settle(tester);
    }
  }

  group('window layout', () {
    testWidgets('1280×800 shows sidebar, chat and the right pane', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);

      expect(find.byType(WorkspaceSidebar), findsOneWidget);
      expect(find.byType(WorkspaceRightPane), findsOneWidget);
      expect(tester.getSize(find.byType(WorkspaceSidebar)).width, 236);
      expect(tester.getSize(find.byType(WorkspaceRightPane)).width, 380);
      expect(find.byTooltip('Show or hide the sidebar'), findsOneWidget);
      expect(find.byTooltip('Show or hide the side panel'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('900×600 fits with a chat open, the widest stored pane and the sidebar', (
      tester,
    ) async {
      useWindow(tester, 900, 600);
      await pumpShell(
        tester,
        stored: const AppSettings(rightPaneVisible: true, rightPaneWidth: 560),
        withChat: true,
      );
      await openChat(tester);

      expect(find.byType(WorkspaceSidebar), findsOneWidget);
      expect(find.byType(WorkspaceRightPane), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.getSize(find.byType(WorkspaceChatArea)).width, greaterThanOrEqualTo(320));
      expect(tester.getSize(find.byType(WorkspaceRightPane)).width, greaterThanOrEqualTo(340));
      expect(tester.takeException(), isNull);
      // The window only limits what is shown; the preference stays.
      expect(settingsOf(tester).settings.rightPaneWidth, 560);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('below 1100 px the right pane starts closed', (tester) async {
      useWindow(tester, 1000, 700);
      await pumpShell(tester);

      expect(find.byType(WorkspaceSidebar), findsOneWidget);
      expect(find.byType(WorkspaceRightPane), findsNothing);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the title bar names the chat and its project', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester, withChat: true);
      expect(find.text('Flarness'), findsOneWidget);

      await openChat(tester);
      expect(find.text('Add a booking screen · avera-hotel'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the right pane paints surfaceAlt; Changes is empty and Run asks for a project', (
      tester,
    ) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);

      final paint = tester.widget<DecoratedBox>(
        find
            .descendant(of: find.byType(WorkspaceRightPane), matching: find.byType(DecoratedBox))
            .first,
      );
      expect((paint.decoration as BoxDecoration).color, AppColors.light.surfaceAlt);
      expect(find.text('No changes yet'), findsOneWidget);
      await tester.tap(find.text('Run'));
      await tester.pump();
      expect(find.text('Select a project to run its app'), findsOneWidget);
      expect(find.textContaining('UI stage'), findsNothing);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the right pane switches between its tabs', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);
      expect(find.text('Changes'), findsWidgets);

      await tester.tap(find.text('Plan'));
      await tester.pump();
      expect(dataOf(tester).paneTab, RightPaneTab.plan);
      await tester.tap(find.text('Run'));
      await tester.pump();
      expect(dataOf(tester).paneTab, RightPaneTab.run);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('panel toggles', () {
    testWidgets('the title bar buttons toggle the panels and save the choice', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);

      await tester.tap(find.byTooltip('Show or hide the sidebar'));
      await settle(tester);
      await tester.tap(find.byTooltip('Show or hide the side panel'));
      await settle(tester);

      expect(find.byType(WorkspaceSidebar), findsNothing);
      expect(find.byType(WorkspaceRightPane), findsNothing);
      expect(settingsOf(tester).settings.sidebarVisible, isFalse);
      expect(settingsOf(tester).settings.rightPaneVisible, isFalse);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets(r'⌘\ and ⌘J toggle the panels and are saved', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);

      await pressWithMeta(tester, LogicalKeyboardKey.backslash);
      await pressWithMeta(tester, LogicalKeyboardKey.keyJ);

      expect(find.byType(WorkspaceSidebar), findsNothing);
      expect(find.byType(WorkspaceRightPane), findsNothing);
      expect(settingsOf(tester).settings.sidebarVisible, isFalse);
      expect(settingsOf(tester).settings.rightPaneVisible, isFalse);

      await pressWithMeta(tester, LogicalKeyboardKey.backslash);
      await pressWithMeta(tester, LogicalKeyboardKey.keyJ);
      expect(find.byType(WorkspaceSidebar), findsOneWidget);
      expect(find.byType(WorkspaceRightPane), findsOneWidget);
      expect(settingsOf(tester).settings.sidebarVisible, isTrue);
      expect(settingsOf(tester).settings.rightPaneVisible, isTrue);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('⌘J on a narrow window opens the pane that was closed by width', (tester) async {
      useWindow(tester, 1000, 700);
      await pumpShell(tester);
      expect(find.byType(WorkspaceRightPane), findsNothing);

      await pressWithMeta(tester, LogicalKeyboardKey.keyJ);
      expect(find.byType(WorkspaceRightPane), findsOneWidget);
      expect(settingsOf(tester).settings.rightPaneVisible, isTrue);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the shortcuts work while a text field has focus', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester, withChat: true);
      await openChat(tester);
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>(),
        isNotNull,
      );

      await pressWithMeta(tester, LogicalKeyboardKey.backslash);
      await pressWithMeta(tester, LogicalKeyboardKey.keyJ);

      expect(find.byType(WorkspaceSidebar), findsNothing);
      expect(find.byType(WorkspaceRightPane), findsNothing);
      expect(settingsOf(tester).settings.sidebarVisible, isFalse);
      expect(settingsOf(tester).settings.rightPaneVisible, isFalse);
      await disposeTestApp(tester, dependencies);
    });
  });

  testWidgets('⌃O shows the next way of the feed, and says which', (tester) async {
    useWindow(tester, 1280, 800);
    await pumpShell(tester, withChat: true);
    await openChat(tester);
    Future<void> press() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await settle(tester);
      await tester.pumpAndSettle();
    }

    await press();
    expect(settingsOf(tester).settings.feedView, FeedView.everything);
    expect(find.text('Feed: Everything'), findsOneWidget);
    // The next one does not wait for the last note to go.
    await press();
    expect(settingsOf(tester).settings.feedView, FeedView.answers);
    expect(find.text('Feed: Only the answers'), findsOneWidget);

    // There is no feed over the code either.
    final tabs = tester
        .state<WorkspaceConfigWidgetState>(find.byType(WorkspaceConfigWidget))
        .codeWorkspace!
        .tabs;
    final mode = tabs.mode;
    tabs.setMode(CodeViewMode.code);
    await settle(tester);
    await press();
    expect(settingsOf(tester).settings.feedView, FeedView.answers);
    tabs.setMode(mode);
    await settle(tester);

    // There is no feed on Settings.
    await pressWithMeta(tester, LogicalKeyboardKey.comma);
    await press();
    expect(settingsOf(tester).settings.feedView, FeedView.answers);
    await disposeTestApp(tester, dependencies);
  });

  group('the keyboard', () {
    bool inComposer() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<PromptComposer>() !=
        null;

    testWidgets('goes to the composer of an opened chat and back to it after a dialog', (
      tester,
    ) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester, withChat: true);
      await openChat(tester);
      expect(inComposer(), isTrue);

      await pressWithMeta(tester, LogicalKeyboardKey.keyK);
      expect(find.byType(Dialog), findsOneWidget);
      expect(inComposer(), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      await settle(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(inComposer(), isTrue);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('leaves the hidden chat on Settings, where Esc and ⌘J go on working', (
      tester,
    ) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester, withChat: true);
      await openChat(tester);

      await pressWithMeta(tester, LogicalKeyboardKey.comma);
      expect(dataOf(tester).view, WorkspaceView.settings);
      expect(inComposer(), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(dataOf(tester).view, WorkspaceView.chat);
      await pressWithMeta(tester, LogicalKeyboardKey.keyJ);
      expect(find.byType(WorkspaceRightPane), findsNothing);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('reaches the close button of a snack bar with Tab', (tester) async {
      useWindow(tester, 1280, 800);
      // Its own messenger: as in the app, the window's Scaffold is the one that shows snack bars.
      await tester.pumpWidget(
        testApp(
          const ScaffoldMessenger(child: WorkspaceConfigWidget()),
          dependencies: dependencies,
          withSettings: true,
        ),
      );
      await settle(tester);
      ScaffoldMessenger.of(tester.element(find.byType(WorkspaceWidget)))
          .showSnackBar(const SnackBar(content: Text('A notice'), showCloseIcon: true));
      await settle(tester);

      bool inSnackBar() =>
          FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<SnackBar>() !=
          null;
      for (var i = 0; i < 40 && !inSnackBar(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(inSnackBar(), isTrue);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('right pane resize', () {
    final handle = find.byKey(const ValueKey<String>('right-pane-resize-handle'));

    testWidgets('dragging the pane edge clamps 340–560 and saves the width', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);

      await tester.drag(handle, const Offset(-500, 0));
      await settle(tester);
      expect(tester.getSize(find.byType(WorkspaceRightPane)).width, 560);
      expect(settingsOf(tester).settings.rightPaneWidth, 560);

      await tester.drag(handle, const Offset(500, 0));
      await settle(tester);
      expect(tester.getSize(find.byType(WorkspaceRightPane)).width, 340);
      expect(settingsOf(tester).settings.rightPaneWidth, 340);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the pane follows the finger and writes to settings only at the end', (
      tester,
    ) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);

      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(-60, 0));
      await gesture.moveBy(const Offset(-20, 0));
      await tester.pump();
      final live = tester.getSize(find.byType(WorkspaceRightPane)).width;
      expect(live, greaterThan(380));
      expect(live, lessThan(560));
      expect(settingsOf(tester).settings.rightPaneWidth, 380);

      await gesture.up();
      await settle(tester);
      expect(settingsOf(tester).settings.rightPaneWidth, live);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('dragging wider at 900 px stops where the chat would drop below 320', (
      tester,
    ) async {
      useWindow(tester, 900, 600);
      await pumpShell(tester, stored: const AppSettings(rightPaneVisible: true), withChat: true);
      await openChat(tester);

      await tester.drag(handle, const Offset(-400, 0));
      await settle(tester);
      expect(tester.getSize(find.byType(WorkspaceChatArea)).width, 320);
      expect(tester.getSize(find.byType(WorkspaceRightPane)).width, 343);
      expect(settingsOf(tester).settings.rightPaneWidth, 343);
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a stored width is used', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester, stored: const AppSettings(rightPaneWidth: 450));
      expect(tester.getSize(find.byType(WorkspaceRightPane)).width, 450);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('screens', () {
    testWidgets('⌘, opens Settings and Esc returns to the same chat', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester, withChat: true);
      await openChat(tester);
      final sessionId = dataOf(tester).sessionId;
      expect(sessionId, isNotNull);
      await tester.enterText(find.byType(TextField), 'half-written prompt');
      await tester.pump();

      await pressWithMeta(tester, LogicalKeyboardKey.comma);
      expect(dataOf(tester).view, WorkspaceView.settings);
      expect(find.byType(WorkspaceSidebar), findsNothing);
      expect(find.byType(WorkspaceRightPane), findsNothing);
      expect(find.byTooltip('Show or hide the side panel'), findsNothing);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Back to chat'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(dataOf(tester).view, WorkspaceView.chat);
      expect(dataOf(tester).sessionId, sessionId);
      expect(find.byType(WorkspaceSidebar), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('half-written prompt'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('Esc in the chat does nothing', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(dataOf(tester).view, WorkspaceView.chat);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('Esc with a menu open keeps Settings open', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);
      dataOf(tester).openView(WorkspaceView.settings);
      await tester.pump();

      showAppMenu<String>(
        context: tester.element(find.byType(WorkspacePageScaffold)),
        anchor: const Rect.fromLTWH(400, 200, 100, 30),
        sections: const <AppMenuSection<String>>[
          AppMenuSection<String>(
            items: <AppMenuItem<String>>[AppMenuItem<String>(value: 'a', title: 'Menu row')],
          ),
        ],
      ).ignore();
      await tester.pumpAndSettle();
      expect(find.text('Menu row'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Menu row'), findsNothing);
      expect(dataOf(tester).view, WorkspaceView.settings);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(dataOf(tester).view, WorkspaceView.chat);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the back button returns to the chat', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);
      dataOf(tester).openView(WorkspaceView.skills);
      await tester.pump();
      expect(find.text('Skills and rules'), findsOneWidget);

      await tester.tap(find.text('Back to chat'));
      await tester.pump();
      expect(dataOf(tester).view, WorkspaceView.chat);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('settings sections switch and show their content', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);
      dataOf(tester).openView(WorkspaceView.settings);
      await tester.pump();

      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Coming soon'), findsNothing);
      await tester.tap(find.text('Permissions'));
      await tester.pump();
      expect(dataOf(tester).section, 'permissions');
      expect(find.text('Coming soon'), findsNothing);
      expect(find.textContaining('UI stage'), findsNothing);
      await tester.tap(find.text('Agents'));
      await tester.pump();
      await tester.pump();
      expect(dataOf(tester).section, 'agents');
      expect(find.text('Claude Code'), findsOneWidget);
      await tester.tap(find.text('MCP servers'));
      await tester.pump();
      await tester.pump();
      expect(dataOf(tester).section, 'mcp');
      expect(find.text('Coming soon'), findsNothing);

      await tester.tap(find.text('Flutter'));
      await tester.pump();
      await tester.pump();
      expect(dataOf(tester).section, 'flutter');
      expect(find.text('Flutter SDK'), findsOneWidget);
      expect(find.text('Coming soon'), findsNothing);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the skills page has Skills and Rules sections', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);
      dataOf(tester).openView(WorkspaceView.skills);
      await tester.pump();
      await settle(tester);

      expect(find.text('feature-architecture'), findsOneWidget);
      expect(find.text('dart-style'), findsNothing);
      await tester.tap(find.text('Rules'));
      await tester.pump();
      expect(find.text('dart-style'), findsOneWidget);
      expect(find.text('feature-architecture'), findsNothing);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the settings page keeps a 220 px navigation on a wide window', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);
      dataOf(tester).openView(WorkspaceView.settings);
      await tester.pump();

      final nav = find.byKey(const ValueKey<String>('page-navigation'));
      expect(tester.getSize(nav).width, 220);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the settings page narrows its navigation under 1100 px', (tester) async {
      useWindow(tester, 1000, 700);
      await pumpShell(tester);
      dataOf(tester).openView(WorkspaceView.settings);
      await tester.pump();

      final nav = find.byKey(const ValueKey<String>('page-navigation'));
      expect(tester.getSize(nav).width, 56);
      expect(find.byTooltip('Agents'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the page content is a centered column of at most 640 px', (tester) async {
      useWindow(tester, 1280, 800);
      await pumpShell(tester);
      dataOf(tester).openView(WorkspaceView.settings);
      await tester.pump();

      final column = find.byKey(const ValueKey<String>('page-content'));
      expect(tester.getSize(column).width, 640);
      // Free space right of the 220 px navigation, split evenly around the column.
      expect(tester.getCenter(column).dx, closeTo(220 + 1 + (1280 - 221) / 2, 1));
      await disposeTestApp(tester, dependencies);
    });
  });

  group('WorkspaceDataController screens', () {
    test('openView, section and backToChat', () {
      final controller = WorkspaceDataController();
      addTearDown(controller.dispose);
      var notified = 0;
      controller.addListener(() => notified++);

      expect(controller.view, WorkspaceView.chat);
      expect(controller.section, isNull);
      controller.openView(WorkspaceView.settings, section: 'mcp');
      expect((controller.view, controller.section), (WorkspaceView.settings, 'mcp'));
      controller.openView(WorkspaceView.settings, section: 'mcp');
      expect(notified, 1);

      controller.backToChat();
      expect((controller.view, controller.section), (WorkspaceView.chat, null));
      controller.backToChat();
      expect(notified, 2);
    });

    group('leaveGuard', () {
      late WorkspaceDataController controller;
      late List<bool> answers;
      var asked = 0;

      setUp(() {
        asked = 0;
        answers = [];
        controller = WorkspaceDataController()
          ..openView(WorkspaceView.skills)
          ..leaveGuard = () async {
            asked++;
            return answers.removeAt(0);
          };
        addTearDown(controller.dispose);
      });

      test('every way off the screen asks, and a no keeps it', () async {
        answers.addAll([false, false]);

        controller
          ..backToChat()
          ..openView(WorkspaceView.settings);
        await pumpEventQueue();

        expect(asked, 2);
        expect(controller.view, WorkspaceView.skills);
      });

      test('a yes leaves', () async {
        answers.add(true);

        controller.openView(WorkspaceView.settings);
        await pumpEventQueue();

        expect(controller.view, WorkspaceView.settings);
      });

      test('a change inside the screen and the chat are not asked about', () async {
        controller.openView(WorkspaceView.skills, section: 'rules');
        expect(asked, 0);
        expect(controller.section, 'rules');

        controller
          ..leaveGuard = null
          ..backToChat()
          ..leaveGuard = (() async => fail('The chat is not guarded'))
          ..openView(WorkspaceView.skills);
        expect(controller.view, WorkspaceView.skills);
      });

      test('whenMayLeave asks once for everything the leaving does', () async {
        answers.add(true);

        controller.whenMayLeave(() {
          controller
            ..selectProject(3)
            ..backToChat();
        });
        await pumpEventQueue();

        expect(asked, 1);
        expect((controller.view, controller.projectId), (WorkspaceView.chat, 3));
      });

      test('a leaving that waited is dropped when the window went elsewhere meanwhile', () async {
        answers.add(true);

        controller
          ..backToChat()
          ..openSkills(itemId: 'rule:user:x');
        await pumpEventQueue();

        expect(controller.view, WorkspaceView.skills);
      });

      test('whenMayLeave drops the leaving after a no', () async {
        answers.add(false);
        var left = false;

        controller.whenMayLeave(() => left = true);
        await pumpEventQueue();

        expect(left, isFalse);
      });
    });

    test('selecting a pane tab', () {
      final controller = WorkspaceDataController();
      addTearDown(controller.dispose);
      expect(controller.paneTab, RightPaneTab.changes);
      controller.selectPaneTab(RightPaneTab.run);
      expect(controller.paneTab, RightPaneTab.run);
    });

    test('screens do not touch the chat selection', () {
      final controller = WorkspaceDataController()
        ..selectProject(1)
        ..selectSession(2)
        ..openView(WorkspaceView.skills);
      addTearDown(controller.dispose);
      controller.backToChat();
      expect((controller.projectId, controller.sessionId), (1, 2));
    });
  });
}
