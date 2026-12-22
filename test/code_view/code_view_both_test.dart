import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery, Value, driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/permission_broker.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/drop_zone/drop_zone.dart';
import 'package:flutter_code_agent/_core/drop_zone/drop_zone_event.dart';
import 'package:flutter_code_agent/app_settings/data/app_settings_repository.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/changes_pane/widgets/changes_tab.dart';
import 'package:flutter_code_agent/changes_pane/widgets/changes_view.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/chat/widgets/chat_feed.dart';
import 'package:flutter_code_agent/chat/widgets/chat_screen.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/code_view/widgets/code_editor_view.dart';
import 'package:flutter_code_agent/code_view/widgets/code_explorer.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/prompt_sending/widgets/prompt_composer.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_right_pane.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_shortcuts.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/test_app.dart';

const String _main = '/p/lib/main.dart';
const String _text = 'void main() {\n  run();\n}\n';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;
  late StreamController<DropZoneEvent> drops;
  late List<int> projects;

  /// The chat of each project.
  late List<int> chats;

  setUp(() {
    drops = StreamController<DropZoneEvent>.broadcast();
    addTearDown(drops.close);
    dependencies = testDependencies(
      codeFilesRepository: MemoryCodeFilesRepository(
        files: <String, String>{_main: _text, '/p/notes.md': '# p\n', '/q/README.md': '# q\n'},
      ),
      codeViewStateRepository: MemoryCodeViewStateRepository(),
      dropZone: DropZone.fromStream(drops.stream),
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  void resize(WidgetTester tester, double width) => tester.view
    ..physicalSize = Size(width, 800)
    ..devicePixelRatio = 1;

  /// The window with projects `p` and `q`, one chat each; the chat of `p` is open unless [select]
  /// is false. The right pane is closed unless [settings] say otherwise.
  Future<WorkspaceConfigWidgetState> pump(
    WidgetTester tester, {
    double width = 1512,
    AppSettings settings = const AppSettings(rightPaneVisible: false),
    Locale locale = const Locale('en'),
    CodeViewMode mode = CodeViewMode.chat,
    bool select = true,
  }) async {
    resize(tester, width);
    addTearDown(tester.view.reset);
    projects = <int>[];
    chats = <int>[];
    await tester.runAsync(() async {
      final database = dependencies.database;
      await AppSettingsRepositoryImpl(database: database).update(settings);
      for (final name in <String>['p', 'q']) {
        final project = await database
            .into(database.projectsTable)
            .insert(ProjectsTableCompanion.insert(path: '/$name', name: name));
        projects.add(project);
        chats.add(
          await database
              .into(database.sessionsTable)
              .insert(
                SessionsTableCompanion.insert(
                  projectId: project,
                  agentId: 'claude',
                  title: Value<String>('Chat of $name'),
                ),
              ),
        );
      }
    });
    await tester.pumpWidget(
      testApp(
        const WorkspaceConfigWidget(),
        dependencies: dependencies,
        withSettings: true,
        locale: locale,
      ),
    );
    await settle(tester);
    final workspace = WorkspaceConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget)));
    if (select) {
      workspace.dataController
        ..selectProject(projects.first)
        ..selectSession(chats.first);
      await settle(tester);
      workspace.codeWorkspace!.tabs.setMode(mode);
      await settle(tester);
    }
    return workspace;
  }

  Future<void> openMain(WidgetTester tester, WorkspaceConfigWidgetState workspace) async {
    await tester.runAsync(() => workspace.codeWorkspace!.tabs.open(_main));
    await settle(tester);
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);
  }

  Finder segment(String label) => find.descendant(
    of: find.byKey(const ValueKey<String>('code-view-switch')),
    matching: find.text(label),
  );

  ChatConfigWidgetState chatOf(WidgetTester tester) =>
      tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget, skipOffstage: false));

  bool editorFocused(WidgetTester tester) {
    final context = FocusManager.instance.primaryFocus?.context;
    return context?.findAncestorWidgetOfExactType<CodeEditorView>() != null;
  }

  double widthOf(WidgetTester tester, Type type) => tester.getSize(find.byType(type)).width;

  final chatDivider = find.byKey(const ValueKey<String>('chat-code-divider'));

  group('the panes', () {
    testWidgets('Both shows the chat beside the explorer and the editor', (tester) async {
      final workspace = await pump(tester);
      await openMain(tester, workspace);

      await tester.tap(segment('Both'));
      await settle(tester);

      expect(find.byType(PromptComposer), findsOneWidget);
      expect(find.byType(CodeExplorer), findsOneWidget);
      expect(widthOf(tester, ChatScreen), 420);
      expect(widthOf(tester, CodeExplorer), 240);
      expect(widthOf(tester, CodeEditorView), 605);
      expect(
        tester.getTopRight(find.byType(ChatScreen)).dx,
        lessThan(tester.getTopLeft(find.byType(CodeExplorer)).dx),
      );
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the switch reads Чат, Оба, Код in Russian', (tester) async {
      await pump(tester, locale: const Locale('ru'));

      expect(segment('Чат'), findsOneWidget);
      expect(segment('Оба'), findsOneWidget);
      expect(segment('Код'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('beside the right pane the chat narrows and the editor keeps 320', (tester) async {
      final workspace = await pump(
        tester,
        mode: CodeViewMode.both,
        settings: const AppSettings(rightPaneVisible: true),
      );
      await openMain(tester, workspace);

      expect(widthOf(tester, ChatScreen), 325);
      expect(widthOf(tester, CodeExplorer), 240);
      expect(widthOf(tester, CodeEditorView), 320);
      expect(widthOf(tester, WorkspaceRightPane), 380);
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the smallest window keeps the chat and the editor, without the explorer', (
      tester,
    ) async {
      final workspace = await pump(tester, width: 900, mode: CodeViewMode.both);
      await openMain(tester, workspace);

      expect(widthOf(tester, ChatScreen), 338);
      expect(find.byType(CodeExplorer), findsNothing);
      expect(widthOf(tester, CodeEditorView), 320);
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('Code with the right pane at 900 hides the explorer', (tester) async {
      final workspace = await pump(
        tester,
        width: 900,
        mode: CodeViewMode.code,
        settings: const AppSettings(rightPaneVisible: true),
      );
      await openMain(tester, workspace);

      expect(find.byType(CodeExplorer), findsNothing);
      expect(widthOf(tester, CodeEditorView), 320);
      expect(widthOf(tester, WorkspaceRightPane), 343);
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('dragging the right pane in Both stops where the editor would lose 320', (
      tester,
    ) async {
      final workspace = await pump(
        tester,
        mode: CodeViewMode.both,
        settings: const AppSettings(rightPaneVisible: true, rightPaneWidth: 560),
      );
      await openMain(tester, workspace);
      final handle = find.byKey(const ValueKey<String>('right-pane-resize-handle'));
      expect(widthOf(tester, WorkspaceRightPane), 385);

      await tester.drag(handle, const Offset(-100, 0));
      await settle(tester);
      expect(widthOf(tester, WorkspaceRightPane), 385);
      expect(widthOf(tester, ChatScreen), 320);
      expect(widthOf(tester, CodeEditorView), 320);

      // The drag starts at the width on screen, not at the wider stored one.
      await tester.drag(handle, const Offset(20, 0));
      await settle(tester);
      expect(widthOf(tester, WorkspaceRightPane), 365);
      expect(widthOf(tester, ChatScreen), 340);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('dragging the explorer stops where it would no longer fit', (tester) async {
      final workspace = await pump(
        tester,
        mode: CodeViewMode.both,
        settings: const AppSettings(rightPaneVisible: true),
      );
      await openMain(tester, workspace);

      await tester.drag(
        find.byKey(const ValueKey<String>('code-explorer-divider')),
        const Offset(200, 0),
      );
      await settle(tester);

      expect(widthOf(tester, CodeExplorer), 285);
      expect(widthOf(tester, ChatScreen), 320);
      expect(widthOf(tester, CodeEditorView), 320);
      expect(widthOf(tester, WorkspaceRightPane), 340);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the divider sets the chat width for every project', (tester) async {
      final workspace = await pump(tester, mode: CodeViewMode.both);
      final database = dependencies.database;
      var writes = 0;
      final updates = database
          .tableUpdates(TableUpdateQuery.onTable(database.appSettingsTable))
          .listen((_) => writes++);
      addTearDown(updates.cancel);

      final gesture = await tester.startGesture(tester.getCenter(chatDivider));
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      final live = widthOf(tester, ChatScreen);
      expect(live, greaterThan(420));
      await gesture.moveBy(Offset(470 - live, 0));
      await tester.pump();
      expect(widthOf(tester, ChatScreen), 470);
      await settle(tester);
      expect(writes, 0);
      await gesture.up();
      await settle(tester);
      expect(widthOf(tester, ChatScreen), 470);
      expect(writes, 1);
      expect(workspace.settingsController.settings.chatPaneWidth, 470);

      workspace.selectProjectFromSidebar(projects.last);
      await settle(tester);
      expect(chatOf(tester).sessionId, chats.last);
      expect(widthOf(tester, ChatScreen), 470);

      await tester.drag(chatDivider, const Offset(-400, 0));
      await settle(tester);
      expect(widthOf(tester, ChatScreen), 320);
      expect(workspace.settingsController.settings.chatPaneWidth, 320);

      // A second drag past the limit leaves nothing to catch up on.
      await tester.drag(chatDivider, const Offset(-400, 0));
      await settle(tester);
      await tester.drag(chatDivider, const Offset(40, 0));
      await settle(tester);
      expect(widthOf(tester, ChatScreen), 360);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a drag cut off by ⌘3 leaves the stored width', (tester) async {
      final workspace = await pump(tester, mode: CodeViewMode.both);
      final gesture = await tester.startGesture(tester.getCenter(chatDivider));
      await gesture.moveBy(const Offset(100, 0));
      await tester.pump();
      expect(widthOf(tester, ChatScreen), greaterThan(420));

      await press(tester, LogicalKeyboardKey.digit3);
      await gesture.up();
      await press(tester, LogicalKeyboardKey.digit2);
      expect(widthOf(tester, ChatScreen), 420);
      expect(workspace.settingsController.settings.chatPaneWidth, 420);

      // The next drag starts from there.
      await tester.drag(chatDivider, const Offset(50, 0));
      await settle(tester);
      expect(widthOf(tester, ChatScreen), 470);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('resizing the window and dragging the chat do not rebuild the panes', (
      tester,
    ) async {
      final workspace = await pump(tester, mode: CodeViewMode.both);
      await openMain(tester, workspace);
      List<Widget> panes() => <Widget>[
        for (final type in <Type>[ChatConfigWidget, CodeExplorer, CodeEditorView])
          tester.widget(find.byType(type)),
      ];
      final before = panes();

      resize(tester, 1480);
      await tester.pump();
      expect(widthOf(tester, CodeEditorView), 573);
      await tester.drag(chatDivider, const Offset(50, 0));
      await settle(tester);
      expect(widthOf(tester, CodeEditorView), 523);

      final after = panes();
      for (var i = 0; i < before.length; i++) {
        expect(after[i], same(before[i]));
      }
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('dragging the explorer does not rebuild what the right pane shows', (tester) async {
      await pump(
        tester,
        width: 1700,
        mode: CodeViewMode.both,
        settings: const AppSettings(rightPaneVisible: true),
      );
      final before = tester.widget(find.byType(ChangesTab));

      await tester.drag(
        find.byKey(const ValueKey<String>('code-explorer-divider')),
        const Offset(30, 0),
      );
      await settle(tester);

      expect(widthOf(tester, CodeExplorer), 270);
      expect(tester.widget(find.byType(ChangesTab)), same(before));
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('hot reload builds the panes again', (tester) async {
      await pump(tester, mode: CodeViewMode.both);
      final before = tester.widget(find.byType(CodeView));
      await tester.pump();
      expect(tester.widget(find.byType(CodeView)), same(before));

      tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
      await tester.pump();

      expect(tester.widget(find.byType(CodeView)), isNot(same(before)));
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the first toggle of the right pane does what is seen', (tester) async {
      final workspace = await pump(
        tester,
        width: 1300,
        mode: CodeViewMode.both,
        settings: const AppSettings(),
      );
      expect(find.byType(WorkspaceRightPane), findsNothing);
      await press(tester, LogicalKeyboardKey.keyJ);
      expect(find.byType(WorkspaceRightPane), findsOneWidget);
      expect(workspace.settingsController.settings.rightPaneVisible, isTrue);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the first toggle closes a right pane that is open by default', (tester) async {
      final workspace = await pump(tester, mode: CodeViewMode.both, settings: const AppSettings());
      expect(find.byType(WorkspaceRightPane), findsOneWidget);
      await press(tester, LogicalKeyboardKey.keyJ);
      expect(find.byType(WorkspaceRightPane), findsNothing);
      expect(workspace.settingsController.settings.rightPaneVisible, isFalse);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('an edit opened from the chat opens a right pane closed by default', (
      tester,
    ) async {
      final workspace = await pump(
        tester,
        width: 1300,
        mode: CodeViewMode.both,
        settings: const AppSettings(),
      );
      expect(find.byType(WorkspaceRightPane), findsNothing);

      workspace.openChange(_main);
      await settle(tester);

      expect(find.byType(WorkspaceRightPane), findsOneWidget);
      expect(workspace.codeWorkspace!.tabs.mode, CodeViewMode.both);
      await disposeTestApp(tester, dependencies);
    });
  });

  group('⌘1, ⌘2 and ⌘3', () {
    testWidgets('choose the mode, also from the composer and the editor', (tester) async {
      final workspace = await pump(tester);
      await openMain(tester, workspace);
      CodeViewMode mode() => workspace.codeWorkspace!.tabs.mode;

      await tester.tap(find.byType(EditableText).last);
      await tester.pump();
      expect(chatOf(tester).composerFocus.hasFocus, isTrue);
      await press(tester, LogicalKeyboardKey.digit2);
      expect(mode(), CodeViewMode.both);
      expect(find.byType(CodeEditorView), findsOneWidget);

      await tester.tap(find.byType(CodeEditor));
      await tester.pump(const Duration(seconds: 1));
      expect(editorFocused(tester), isTrue);
      await press(tester, LogicalKeyboardKey.digit3);
      expect(mode(), CodeViewMode.code);
      expect(find.byType(PromptComposer), findsNothing);
      await press(tester, LogicalKeyboardKey.digit1);
      expect(mode(), CodeViewMode.chat);
      expect(find.byType(CodeView), findsNothing);
      expect(workspace.codeWorkspace!.tabs.active!.editing.text, _text);
      await disposeTestApp(tester, dependencies);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('go on working after a click took the focus from the composer', (tester) async {
      final workspace = await pump(tester);
      Future<void> clickComposer() async {
        await tester.tap(find.byType(EditableText).last, kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(chatOf(tester).composerFocus.hasFocus, isTrue);
      }

      await clickComposer();
      await tester.tap(segment('Both'), kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(chatOf(tester).composerFocus.hasFocus, isFalse);
      await press(tester, LogicalKeyboardKey.digit3);
      expect(workspace.codeWorkspace!.tabs.mode, CodeViewMode.code);
      await press(tester, LogicalKeyboardKey.digit2);

      // The code pane with no file open.
      await clickComposer();
      await tester.tapAt(
        tester.getBottomRight(find.byType(CodeView)) - const Offset(40, 40),
        kind: PointerDeviceKind.mouse,
      );
      await settle(tester);
      expect(tester.widget<CodeView>(find.byType(CodeView)).focusNode!.hasFocus, isTrue);
      await press(tester, LogicalKeyboardKey.backslash);
      expect(workspace.settingsController.settings.sidebarVisible, isFalse);
      await press(tester, LogicalKeyboardKey.digit1);
      expect(workspace.codeWorkspace!.tabs.mode, CodeViewMode.chat);
      await disposeTestApp(tester, dependencies);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('do nothing on Settings', (tester) async {
      final workspace = await pump(tester);
      workspace.dataController.openView(WorkspaceView.settings);
      await settle(tester);

      await press(tester, LogicalKeyboardKey.digit3);

      expect(workspace.codeWorkspace!.tabs.mode, CodeViewMode.chat);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('do nothing without a project', (tester) async {
      final workspace = await pump(tester, select: false);

      await press(tester, LogicalKeyboardKey.digit3);

      expect(workspace.codeWorkspace, isNull);
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('go on working with no chat and no file open', (tester) async {
      final workspace = await pump(tester);
      workspace.dataController.selectSession(null);
      await settle(tester);

      for (final (key, mode) in <(LogicalKeyboardKey, CodeViewMode)>[
        (LogicalKeyboardKey.digit3, CodeViewMode.code),
        (LogicalKeyboardKey.digit1, CodeViewMode.chat),
        (LogicalKeyboardKey.digit2, CodeViewMode.both),
        (LogicalKeyboardKey.digit3, CodeViewMode.code),
        (LogicalKeyboardKey.digit2, CodeViewMode.both),
      ]) {
        await press(tester, key);
        expect(workspace.codeWorkspace!.tabs.mode, mode);
      }
      await disposeTestApp(tester, dependencies);
    });
  });

  group('switching', () {
    /// Forty messages, so the feed scrolls.
    Future<void> fill(WidgetTester tester) async {
      await tester.runAsync(() async {
        final live = await dependencies.agentHub.session(chats.first);
        for (var i = 0; i < 40; i++) {
          await live.store.addDurable(
            SessionEventOrigin.user,
            SessionEventKind.prompt,
            <String, Object?>{
              'prompt': <Map<String, Object?>>[
                <String, Object?>{'type': 'text', 'text': 'Message $i'},
              ],
            },
          );
        }
      });
      await settle(tester);
    }

    testWidgets('keeps the draft, the scroll, the tab and the caret', (tester) async {
      final workspace = await pump(tester);
      await fill(tester);
      await openMain(tester, workspace);
      final document = workspace.codeWorkspace!.tabs.active!;
      const caret = CodeLineSelection.collapsed(index: 1, offset: 4);
      document.editing.selection = caret;
      await tester.enterText(find.byType(EditableText).last, 'my draft');
      final feed = find.descendant(
        of: find.byType(ChatFeed, skipOffstage: false),
        matching: find.byType(Scrollable, skipOffstage: false),
        skipOffstage: false,
      );
      ScrollPosition position() => tester.state<ScrollableState>(feed.first).position;
      position().jumpTo(300);
      await tester.pump();
      Element chat() => tester.element(find.byType(ChatScreen, skipOffstage: false));
      Element editor() => tester.element(find.byType(CodeEditorView));
      final chatElement = chat();

      await tester.tap(segment('Both'));
      await settle(tester);
      expect(chat(), same(chatElement));
      final editorElement = editor();

      await tester.tap(segment('Code'));
      await settle(tester);
      expect(chat(), same(chatElement));
      expect(editor(), same(editorElement));
      expect(find.byType(PromptComposer), findsNothing);

      await tester.tap(segment('Both'));
      await settle(tester);
      expect(chat(), same(chatElement));
      expect(editor(), same(editorElement));

      await tester.tap(segment('Chat'));
      await settle(tester);
      expect(chat(), same(chatElement));
      expect(find.byType(CodeView), findsNothing);
      expect(find.text('my draft'), findsOneWidget);
      expect(position().pixels, 300);
      expect(workspace.codeWorkspace!.tabs.active, same(document));
      expect(document.editing.selection, caret);
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a narrow window hides the code and brings it back', (tester) async {
      final workspace = await pump(
        tester,
        mode: CodeViewMode.both,
        settings: const AppSettings(rightPaneVisible: true),
      );
      await openMain(tester, workspace);
      final document = workspace.codeWorkspace!.tabs.active!;
      document.editing
        ..selection = const CodeLineSelection.collapsed(index: 0, offset: 0)
        ..replaceSelection('// edited ');
      await settle(tester);
      final caret = document.editing.selection;
      expect(find.byType(CodeView), findsOneWidget);

      resize(tester, 1100);
      await settle(tester);
      expect(find.byType(CodeView), findsNothing);
      expect(chatDivider, findsNothing);
      expect(widthOf(tester, ChatScreen), 483);
      expect(workspace.codeWorkspace!.tabs.mode, CodeViewMode.both);

      resize(tester, 1512);
      await settle(tester);
      expect(find.byType(CodeView), findsOneWidget);
      expect(workspace.codeWorkspace!.tabs.mode, CodeViewMode.both);
      expect(document.editing.text, '// edited $_text');
      expect(document.editing.selection, caret);
      expect(document.dirty, isTrue);
      document.editing.undo();
      expect(document.editing.text, _text);
      await settle(tester);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the sidebar opens the newest chat in Both, and not in Code', (tester) async {
      final workspace = await pump(tester, mode: CodeViewMode.both);

      workspace.selectProjectFromSidebar(projects.last);
      await settle(tester);
      expect(workspace.codeWorkspace!.tabs.mode, CodeViewMode.both);
      expect(workspace.dataController.sessionId, chats.last);

      workspace.codeWorkspace!.tabs.setMode(CodeViewMode.code);
      workspace.selectProjectFromSidebar(projects.first);
      await settle(tester);
      expect(workspace.codeWorkspace!.tabs.mode, CodeViewMode.code);
      expect(workspace.dataController.sessionId, isNull);
      await disposeTestApp(tester, dependencies);
    });

    for (final (before, after) in const <(CodeViewMode, CodeViewMode)>[
      (CodeViewMode.both, CodeViewMode.both),
      (CodeViewMode.chat, CodeViewMode.code),
    ]) {
      testWidgets('a file opened from Changes in ${before.name} shows in ${after.name}', (
        tester,
      ) async {
        final workspace = await pump(
          tester,
          mode: before,
          settings: const AppSettings(rightPaneVisible: true),
        );

        tester.widget<ChangesView>(find.byType(ChangesView)).onOpenFile(_main);
        await settle(tester);

        expect(workspace.codeWorkspace!.tabs.mode, after);
        expect(workspace.codeWorkspace!.tabs.active?.path, _main);
        expect(find.byType(CodeEditorView), findsOneWidget);
        await disposeTestApp(tester, dependencies);
      });
    }
  });

  testWidgets('a file opened from Changes in Both without room for the code switches to Code', (
    tester,
  ) async {
    final workspace = await pump(
      tester,
      width: 1100,
      mode: CodeViewMode.both,
      settings: const AppSettings(rightPaneVisible: true),
    );
    expect(find.byType(CodeView), findsNothing);

    tester.widget<ChangesView>(find.byType(ChangesView)).onOpenFile(_main);
    await settle(tester);

    expect(workspace.codeWorkspace!.tabs.mode, CodeViewMode.code);
    expect(tester.widget<CodeEditorView>(find.byType(CodeEditorView)).document.path, _main);

    await press(tester, LogicalKeyboardKey.digit2);
    expect(workspace.codeWorkspace!.tabs.mode, CodeViewMode.both);
    await disposeTestApp(tester, dependencies);
  });

  group('focus', () {
    testWidgets('the first file opened from Changes in Both takes it', (tester) async {
      await pump(
        tester,
        mode: CodeViewMode.both,
        settings: const AppSettings(rightPaneVisible: true),
      );
      chatOf(tester).composerFocus.requestFocus();
      await tester.pump();

      tester.widget<ChangesView>(find.byType(ChangesView)).onOpenFile(_main);
      await settle(tester);

      expect(editorFocused(tester), isTrue);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('removing the project from the code leaves no request behind', (tester) async {
      final workspace = await pump(tester, mode: CodeViewMode.both);
      await openMain(tester, workspace);
      await tester.tap(find.byType(CodeEditor));
      await tester.pump(const Duration(seconds: 1));
      expect(editorFocused(tester), isTrue);

      workspace.projectRemovalController.remove(projects.first);
      await settle(tester);
      expect(workspace.codeWorkspace, isNull);
      expect(find.byType(CodeView), findsNothing);

      // Whatever the user focuses next keeps it when the other project is selected.
      final window = find.descendant(
        of: find.byType(WorkspaceShortcuts),
        matching: find.byType(ExcludeFocus),
      );
      final elsewhere = FocusScope.of(tester.element(window.first))..requestScopeFocus();
      await tester.pump();
      expect(elsewhere.hasPrimaryFocus, isTrue);
      workspace.dataController.selectProject(projects.last);
      await settle(tester);
      expect(workspace.codeWorkspace, isNotNull);
      expect(elsewhere.hasPrimaryFocus, isTrue);
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('the hidden pane gives its focus to the visible one', (tester) async {
      final workspace = await pump(tester, mode: CodeViewMode.both);
      await openMain(tester, workspace);
      final composer = chatOf(tester).composerFocus..requestFocus();
      await tester.pump();

      await press(tester, LogicalKeyboardKey.digit3);
      expect(editorFocused(tester), isTrue);

      await press(tester, LogicalKeyboardKey.digit1);
      expect(composer.hasPrimaryFocus, isTrue);

      // Straight from the chat, where the editor is not on screen yet.
      await press(tester, LogicalKeyboardKey.digit3);
      expect(editorFocused(tester), isTrue);
      await disposeTestApp(tester, dependencies);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('the composer keeps it when the code appears beside it', (tester) async {
      final workspace = await pump(tester);
      await openMain(tester, workspace);
      final composer = chatOf(tester).composerFocus..requestFocus();
      await tester.pump();

      await press(tester, LogicalKeyboardKey.digit2);

      expect(find.byType(CodeEditorView), findsOneWidget);
      expect(composer.hasPrimaryFocus, isTrue);
      await disposeTestApp(tester, dependencies);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('the editor gives it to the composer when a narrow window hides the code', (
      tester,
    ) async {
      final workspace = await pump(
        tester,
        mode: CodeViewMode.both,
        settings: const AppSettings(rightPaneVisible: true),
      );
      await openMain(tester, workspace);
      await tester.tap(find.byType(CodeEditor));
      await tester.pump(const Duration(seconds: 1));
      expect(editorFocused(tester), isTrue);

      resize(tester, 1100);
      await settle(tester);

      expect(chatOf(tester).composerFocus.hasPrimaryFocus, isTrue);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a click on Code moves it to the editor', (tester) async {
      final workspace = await pump(tester, mode: CodeViewMode.both);
      await openMain(tester, workspace);
      // A click outside the field takes its focus before the switch hears of it.
      await tester.tap(find.byType(EditableText).last, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(chatOf(tester).composerFocus.hasFocus, isTrue);

      await tester.tap(segment('Code'), kind: PointerDeviceKind.mouse);
      await settle(tester);

      expect(editorFocused(tester), isTrue);
      await disposeTestApp(tester, dependencies);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('a file clicked in the explorer takes it in Both', (tester) async {
      final workspace = await pump(tester, mode: CodeViewMode.both);
      chatOf(tester).composerFocus.requestFocus();
      await tester.pump();

      await tester.tap(find.text('notes.md'), kind: PointerDeviceKind.mouse);
      await settle(tester);

      expect(workspace.codeWorkspace!.tabs.active?.path, '/p/notes.md');
      expect(editorFocused(tester), isTrue);
      await disposeTestApp(tester, dependencies);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });

  group('beside a working chat', () {
    const requestId = 'claude#1#9';

    testWidgets('Esc in the editor leaves the agent running', (tester) async {
      final workspace = await pump(tester, mode: CodeViewMode.both);
      await openMain(tester, workspace);
      final live = (await tester.runAsync(() => dependencies.agentHub.session(chats.first)))!;
      live.status.value = SessionStatus.running;
      await settle(tester);
      await tester.tap(find.byType(CodeEditor));
      await tester.pump(const Duration(seconds: 1));
      expect(editorFocused(tester), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(live.status.value, SessionStatus.running);

      // The agent waits for an answer: Esc in the composer is what declines it.
      PermissionDecision? decision;
      await tester.runAsync(() async {
        dependencies.agentHub.permissions
            .wait(requestId, sessionId: chats.first)
            .then((answer) => decision = answer)
            .ignore();
        await live.store.addDurable(
          SessionEventOrigin.agent,
          SessionEventKind.permissionRequest,
          <String, Object?>{
            'requestId': requestId,
            'params': <String, Object?>{
              'toolCall': <String, Object?>{
                'title': 'Run ls',
                'rawInput': <String, Object?>{'command': 'ls'},
              },
              'options': <Map<String, Object?>>[
                <String, Object?>{'optionId': 'once', 'name': 'Once', 'kind': 'allow_once'},
                <String, Object?>{'optionId': 'no', 'name': 'No', 'kind': 'reject_once'},
              ],
            },
          },
        );
      });
      live.status.value = SessionStatus.awaitingPermission;
      await settle(tester);
      expect(find.text('Run this command?'), findsOneWidget);
      expect(editorFocused(tester), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(decision, isNull);
      expect(live.status.value, SessionStatus.awaitingPermission);

      chatOf(tester).composerFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(decision, isA<PermissionSelected>().having((d) => d.optionId, 'optionId', 'no'));
      await disposeTestApp(tester, dependencies);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('a drop on the code is not attached to the chat', (tester) async {
      final workspace = await pump(tester, mode: CodeViewMode.both);
      await openMain(tester, workspace);
      Future<void> drop(Offset at, String path) async {
        drops.add(DropZoneEvent$Drop(dx: at.dx, dy: at.dy, paths: <String>[path]));
        await settle(tester);
      }

      await drop(tester.getCenter(find.byType(CodeEditorView)), '/elsewhere/code.txt');
      await drop(tester.getCenter(find.byType(CodeExplorer)), '/elsewhere/explorer.txt');
      expect(chatOf(tester).files.value, isEmpty);

      await drop(tester.getCenter(find.byType(ChatScreen)), '/elsewhere/chat.txt');
      expect(chatOf(tester).files.value.map((file) => file.path), <String>['/elsewhere/chat.txt']);
      await disposeTestApp(tester, dependencies);
    });
  });
}
