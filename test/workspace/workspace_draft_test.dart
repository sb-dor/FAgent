import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/prompt_sending/widgets/prompt_composer.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

  final field = find.descendant(of: find.byType(PromptComposer), matching: find.byType(TextField));
  String text(WidgetTester tester) => tester.widget<TextField>(field).controller!.text;

  Future<void> open(WidgetTester tester, int chat) async {
    tester
        .state<WorkspaceConfigWidgetState>(find.byType(WorkspaceConfigWidget))
        .openChat(project, chat);
    await settle(tester);
  }

  testWidgets('what is typed stays with its chat', (tester) async {
    tester.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/work/shop', name: 'shop'));
      Future<int> add(String title) => database
          .into(database.sessionsTable)
          .insert(
            SessionsTableCompanion.insert(
              projectId: project,
              agentId: 'claude',
              title: Value<String>(title),
            ),
          );
      cart = await add('Cart');
      menu = await add('Menu');
    });
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);

    await open(tester, cart);
    await tester.enterText(field, 'Make the total');
    await tester.pump();

    // At once: before the pause after which it is written.
    await open(tester, menu);
    expect(text(tester), isEmpty);
    await tester.enterText(field, 'Add the soup');
    await tester.pump();

    await open(tester, cart);
    expect(text(tester), 'Make the total');
    await tester.enterText(field, '');
    await tester.pump();

    await open(tester, menu);
    expect(text(tester), 'Add the soup');
    await open(tester, cart);
    expect(text(tester), isEmpty);
    await disposeTestApp(tester, dependencies);
  });
}
