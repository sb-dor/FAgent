import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/workspace/widgets/shortcuts_settings_section.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key, {bool shift = false}) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await settle(tester);
  }

  Future<void> pump(WidgetTester tester, List<Map<String, Object?>> options) async {
    tester.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    dependencies = testDependencies();
    final database = dependencies.database;
    final (project, chat) = (await tester.runAsync(() async {
      final project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      final chat = await database
          .into(database.sessionsTable)
          .insert(
            SessionsTableCompanion.insert(
              projectId: project,
              agentId: 'claude',
              title: const Value<String>('chat'),
            ),
          );
      return (project, chat);
    }))!;
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);
    tester
        .state<WorkspaceConfigWidgetState>(find.byType(WorkspaceConfigWidget))
        .openChat(project, chat);
    await settle(tester);
    final live = (await tester.runAsync(() => dependencies.agentHub.session(chat)))!;
    live.configOptions.value = options;
    live.status.value = SessionStatus.idle;
    await settle(tester);
  }

  Map<String, Object?> option(String id, Map<String, String> choices) => <String, Object?>{
    'id': id,
    'name': id,
    'category': id,
    'type': 'select',
    'currentValue': choices.keys.first,
    'options': <Object?>[
      for (final MapEntry(key: value, value: name) in choices.entries)
        <String, Object?>{'value': value, 'name': name},
    ],
  };
  final options = <Map<String, Object?>>[
    option('mode', <String, String>{'default': 'Manual', 'plan': 'Plan only'}),
    option('model', <String, String>{'opus': 'Opus', 'haiku': 'Haiku'}),
  ];

  testWidgets('⇧⌘M and ⇧⌘I open the menus under the field', (tester) async {
    await pump(tester, options);
    await press(tester, LogicalKeyboardKey.keyM, shift: true);
    expect(find.text('Plan only'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.text('Plan only'), findsNothing);

    await press(tester, LogicalKeyboardKey.keyI, shift: true);
    expect(find.text('Haiku'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('do nothing before the agent has told its settings', (tester) async {
    await pump(tester, const <Map<String, Object?>>[]);
    await press(tester, LogicalKeyboardKey.keyM, shift: true);
    await press(tester, LogicalKeyboardKey.keyI, shift: true);
    expect(tester.takeException(), isNull);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('⌘+, ⌘− and ⌘0 change the size of the window', (tester) async {
    await pump(tester, options);
    double zoom() => tester
        .state<WorkspaceConfigWidgetState>(find.byType(WorkspaceConfigWidget))
        .settingsController
        .settings
        .zoom;
    await press(tester, LogicalKeyboardKey.equal);
    await press(tester, LogicalKeyboardKey.equal, shift: true);
    expect(zoom(), 1.2);
    await press(tester, LogicalKeyboardKey.minus);
    expect(zoom(), 1.1);
    await press(tester, LogicalKeyboardKey.digit0);
    expect(zoom(), 1);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('⌘/ shows the list of keys', (tester) async {
    await pump(tester, options);
    await press(tester, LogicalKeyboardKey.slash);
    expect(find.byType(ShortcutsSettingsSection), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });
}
