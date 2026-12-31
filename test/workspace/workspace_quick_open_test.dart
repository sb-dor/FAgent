import 'dart:io' as io;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/app_settings/data/app_settings_repository.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/code_view/models/code_view_state.dart';
import 'package:flutter_code_agent/code_view/widgets/code_editor_view.dart';
import 'package:flutter_code_agent/code_view/widgets/code_explorer.dart';
import 'package:flutter_code_agent/code_view/widgets/code_view.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../support/memory_code_files_repository.dart';
import '../support/memory_code_view_state_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;

  /// A folder on disk, because ⌘P lists the real files.
  late String root;
  late String main;
  late String other;

  setUp(() {
    final folder = io.Directory.systemTemp.createTempSync('quick_open');
    addTearDown(() => folder.deleteSync(recursive: true));
    root = folder.path;
    main = p.join(root, 'lib', 'main.dart');
    other = p.join(root, 'lib', 'other.dart');
    for (final path in <String>[main, other]) {
      io.File(path).createSync(recursive: true);
    }
    dependencies = testDependencies(
      codeFilesRepository: MemoryCodeFilesRepository(
        files: <String, String>{main: 'void main() {}\n', other: 'int other = 0;\n'},
      ),
      codeViewStateRepository: MemoryCodeViewStateRepository(),
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The window with the project and its chat open.
  Future<WorkspaceConfigWidgetState> pump(
    WidgetTester tester, {
    required CodeViewMode mode,
    double width = 1100,
    bool rightPane = false,
    Locale locale = const Locale('en'),
  }) async {
    tester.view
      ..physicalSize = Size(width, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late int project;
    late int chat;
    await tester.runAsync(() async {
      final database = dependencies.database;
      await AppSettingsRepositoryImpl(database: database)
          .update(AppSettings(rightPaneVisible: rightPane));
      project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: root, name: 'p'));
      chat = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: project, agentId: 'claude'));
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
    workspace.dataController
      ..selectProject(project)
      ..selectSession(chat);
    await settle(tester);
    workspace.codeWorkspace!.tabs.setMode(mode);
    await settle(tester);
    return workspace;
  }

  Future<void> clickComposer(WidgetTester tester) async {
    await tester.tap(find.byType(EditableText).last, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(
      tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget)).composerFocus.hasFocus,
      isTrue,
    );
  }

  /// ⌘P, [times] in a row before the next frame.
  Future<void> pressP(WidgetTester tester, {int times = 1}) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);
  }

  bool editorFocused() =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<CodeEditorView>() !=
      null;

  Future<void> pick(WidgetTester tester, String name) async {
    await tester.enterText(
      find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)),
      name,
    );
    // The files come from the disk: that takes its time while other tests run.
    final found = find.descendant(
      of: find.byType(Dialog),
      matching: find.textContaining('$name.dart', findRichText: true),
    );
    for (var i = 0; i < 25 && found.evaluate().isEmpty; i++) {
      await settle(tester);
    }
    expect(found, findsWidgets);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  void testWindow(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, (tester) async {
        await body(tester);
        expect(tester.takeException(), isNull);
        await disposeTestApp(tester, dependencies);
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWindow('⌘P in the composer opens the first file, which takes the keyboard', (tester) async {
    final workspace = await pump(tester, mode: CodeViewMode.both);
    expect(find.byType(CodeExplorer), findsNothing);
    await clickComposer(tester);

    await pressP(tester);
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('lib/main.dart'), findsOneWidget);
    await pick(tester, 'main');

    expect(find.byType(Dialog), findsNothing);
    expect(workspace.codeWorkspace!.tabs.active?.path, main);
    expect(editorFocused(), isTrue);

    // From the editor, and the place it leaves is recorded.
    expect(workspace.codeWorkspace!.history.canGoBack, isFalse);
    await pressP(tester);
    await pick(tester, 'other');
    expect(workspace.codeWorkspace!.tabs.active?.path, other);
    expect(editorFocused(), isTrue);
    expect(workspace.codeWorkspace!.history.canGoBack, isTrue);
  });

  testWindow('⌘P works while no field has the keyboard', (tester) async {
    await pump(tester, mode: CodeViewMode.code);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    await pressP(tester);

    expect(find.byType(Dialog), findsOneWidget);
  });

  testWindow('⌘P pressed again opens no second dialog', (tester) async {
    await pump(tester, mode: CodeViewMode.both);
    await clickComposer(tester);

    await pressP(tester, times: 2);
    expect(find.byType(Dialog), findsOneWidget);
    await pressP(tester);
    expect(find.byType(Dialog), findsOneWidget);

    // Closed without a choice it gives the keyboard back, and opens again.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(
      tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget)).composerFocus.hasFocus,
      isTrue,
    );
    await pressP(tester);
    expect(find.byType(Dialog), findsOneWidget);
  });

  testWindow('⌘P does nothing in Chat', (tester) async {
    await pump(tester, mode: CodeViewMode.chat);
    await clickComposer(tester);

    await pressP(tester);

    expect(find.byType(Dialog), findsNothing);
  });

  testWindow('⌘P does nothing in Both without room for the code', (tester) async {
    await pump(tester, mode: CodeViewMode.both, rightPane: true);
    expect(find.byType(CodeView), findsNothing);
    await clickComposer(tester);

    await pressP(tester);

    expect(find.byType(Dialog), findsNothing);
  });

  testWindow('⌘P does nothing on Settings', (tester) async {
    final workspace = await pump(tester, mode: CodeViewMode.code);
    workspace.dataController.openView(WorkspaceView.settings);
    await settle(tester);

    await pressP(tester);

    expect(find.byType(Dialog), findsNothing);
  });

  for (final (locale, beside, alone) in const <(Locale, String, String)>[
    (Locale('en'), 'Choose a file on the left or press ⌘P', 'Press ⌘P to open a file'),
    (Locale('ru'), 'Выберите файл слева или нажмите ⌘P', 'Нажмите ⌘P, чтобы открыть файл'),
  ]) {
    testWindow('the hint names the explorer only when it is there ($locale)', (tester) async {
      await pump(tester, mode: CodeViewMode.both, locale: locale);
      expect(find.byType(CodeExplorer), findsNothing);
      expect(find.text(alone), findsOneWidget);
      expect(find.text(beside), findsNothing);

      tester.view.physicalSize = const Size(1512, 800);
      await settle(tester);
      expect(find.byType(CodeExplorer), findsOneWidget);
      expect(find.text(beside), findsOneWidget);
      expect(find.text(alone), findsNothing);
    });
  }
}
