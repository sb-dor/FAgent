import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_shell_command_repository.dart';
import '../support/test_app.dart';

/// A command that is started from the message field of an open chat.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late MemoryShellCommandRepository commands;
  late Dependencies dependencies;
  late ChatConfigWidgetState state;
  late int chatId;

  setUp(() {
    commands = MemoryShellCommandRepository();
    dependencies = testDependencies(shellCommandRepository: commands);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(WidgetTester tester) async {
    useDesktopView(tester);
    final database = dependencies.database;
    final projectId = (await tester.runAsync(() async {
      final projectId = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      chatId = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));
      return projectId;
    }))!;
    await tester.pumpWidget(
      testApp(
        dependencies: dependencies,
        withSettings: true,
        ChatConfigWidget(
          sessionId: chatId,
          project: Project(id: projectId, path: '/tmp', name: 'p', isFlutter: false),
        ),
      ),
    );
    await settle(tester);
    state = tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget));
    state.composerFocus.requestFocus();
    await settle(tester);
  }

  Future<int> events(WidgetTester tester) async => (await tester.runAsync(
    () => dependencies.database.select(dependencies.database.sessionEventsTable).get(),
  ))!.length;

  Future<void> enter(WidgetTester tester, String text) async {
    state.textController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
  }

  testWidgets('runs in the folder of the chat; the agent hears nothing, its output is a draft', (
    tester,
  ) async {
    await pump(tester);
    await enter(tester, '!flutter test');
    expect(commands.commands, <(String, String)>[('flutter test', '/tmp')]);
    expect(await events(tester), 0);
    expect(state.textController.text, '');
    expect(find.text('flutter test'), findsOneWidget);

    // What is written meanwhile stays under the output, with its caret.
    state.textController.value = const TextEditingValue(
      text: 'why?',
      selection: TextSelection.collapsed(offset: 3),
    );
    commands.runs.single.finish('1 failed', exitCode: 1);
    await settle(tester);
    const block = '```console\n\$ flutter test\n1 failed\n[exit code 1]\n```\n\n';
    expect(state.textController.text, '${block}why?');
    expect(state.textController.selection.baseOffset, block.length + 3);
    expect(find.text('flutter test'), findsNothing);
    expect(await events(tester), 0);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('can be stopped, and a second one waits in the field', (tester) async {
    await pump(tester);
    await enter(tester, '!serve');
    await enter(tester, '!ls');
    expect(commands.commands, hasLength(1));
    expect(state.textController.text, '!ls');

    await tester.tap(find.byTooltip('Stop the command'));
    await settle(tester);
    expect(commands.runs.single.isStopped, isTrue);
    expect(state.textController.text, contains('[stopped by the user]'));
    expect(state.textController.text, endsWith('\n\n!ls'));
    await disposeTestApp(tester, dependencies);
    expect(commands.runs, hasLength(1));
  });

  testWidgets('ends with the chat', (tester) async {
    await pump(tester);
    await enter(tester, '!serve');
    await disposeTestApp(tester, dependencies);
    expect(commands.runs.single.isStopped, isTrue);
  });

  testWidgets('one that cannot be started comes back into the field', (tester) async {
    commands.error = Exception('no such folder');
    await pump(tester);
    await enter(tester, '!ls');
    expect(find.textContaining('The command was not started'), findsOneWidget);
    expect(state.textController.text, '!ls');
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a text put there by something else is never a command', (tester) async {
    await pump(tester);
    state.insertDraft('!rm -rf .');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(commands.commands, isEmpty);
    await disposeTestApp(tester, dependencies);
  });
}
