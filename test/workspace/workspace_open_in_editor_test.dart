import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/gestures.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/external_editors/models/external_editor.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_external_editors_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;
  late MemoryExternalEditorsRepository editors;

  setUp(() {
    editors = MemoryExternalEditorsRepository();
    dependencies = testDependencies(externalEditorsRepository: editors);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pump(WidgetTester tester) async {
    useDesktopView(tester);
    final database = dependencies.database;
    await tester.runAsync(() async {
      final project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/work/shop', name: 'shop'));
      final copy = await database
          .into(database.projectsTable)
          .insert(
            ProjectsTableCompanion.insert(
              path: '/copies/shop-1',
              name: 'shop',
              parentId: Value<int?>(project),
            ),
          );
      for (final (id, title) in <(int, String)>[(project, 'Cart'), (copy, 'Menu')]) {
        await database
            .into(database.sessionsTable)
            .insert(
              SessionsTableCompanion.insert(
                projectId: id,
                agentId: 'claude',
                title: Value<String>(title),
              ),
            );
      }
    });
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);
  }

  Future<void> openProjectMenu(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.more_horiz).first);
    await settle(tester);
  }

  testWidgets('a project is opened in the editor the user picks', (tester) async {
    editors.editors = <ExternalEditor>[
      ExternalEditor.vsCode,
      ExternalEditor.androidStudio,
      ExternalEditor.xcode,
    ];
    await pump(tester);
    await openProjectMenu(tester);
    await tester.tap(find.text('Open in…'));
    await settle(tester);
    expect(find.text('Xcode'), findsNothing);
    await tester.tap(find.text('Android Studio'));
    await settle(tester);
    expect(editors.opened, <(ExternalEditor, String)>[
      (ExternalEditor.androidStudio, '/work/shop'),
    ]);

    editors.error = Exception('no');
    await openProjectMenu(tester);
    await tester.tap(find.text('Open in…'));
    await settle(tester);
    await tester.tap(find.text('VS Code'));
    await settle(tester);
    expect(find.text('Something went wrong'), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('one editor is named in the menu; without one there is no row', (tester) async {
    await pump(tester);
    await openProjectMenu(tester);
    expect(find.textContaining('Open in'), findsNothing);
    await tester.tapAt(const Offset(2, 700));
    await settle(tester);

    // Installed meanwhile: the menu looks again each time.
    editors.editors = <ExternalEditor>[ExternalEditor.zed];
    await openProjectMenu(tester);
    await tester.tapAt(const Offset(2, 700));
    await settle(tester);
    await openProjectMenu(tester);
    await tester.tap(find.text('Open in Zed'));
    await settle(tester);
    expect(editors.opened.single.$2, '/work/shop');
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the menu of a chat opens the copy it works in', (tester) async {
    editors.editors = <ExternalEditor>[ExternalEditor.zed];
    await pump(tester);
    await tester.tap(find.text('Cart'), buttons: kSecondaryButton);
    await settle(tester);
    expect(find.text('Open in Zed'), findsNothing);
    await tester.tapAt(const Offset(2, 700));
    await settle(tester);

    await tester.tap(find.text('Menu'), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text('Open in Zed'));
    await settle(tester);
    expect(editors.opened.single.$2, '/copies/shop-1');
    await disposeTestApp(tester, dependencies);
  });
}
