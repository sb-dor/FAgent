import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/prompt_history/widgets/history_suggestions.dart';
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

  late int projectId;

  Future<void> show(WidgetTester tester, {Future<void> Function(String text)? naming}) async {
    await tester.pumpWidget(
      testApp(
        dependencies: dependencies,
        withSettings: true,
        ChatConfigWidget(
          sessionId: chatId,
          project: Project(
            id: projectId,
            path: '/tmp',
            name: 'p',
            isFlutter: false,
            trustedAt: DateTime(2026),
          ),
          beforeFirstMessage: naming,
        ),
      ),
    );
    await settle(tester);
    state = tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget));
    state.composerFocus.requestFocus();
    await settle(tester);
  }

  Future<void> pump(
    WidgetTester tester, {
    Future<void> Function(String text)? beforeFirstMessage,
  }) async {
    useDesktopView(tester);
    final database = dependencies.database;
    projectId = (await tester.runAsync(() async {
      final projectId = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      chatId = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));
      return projectId;
    }))!;
    await show(tester, naming: beforeFirstMessage);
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
    // Under an output it would be a message to the agent.
    expect(state.textController.text, '!ls');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(commands.commands.last, ('ls', '/tmp'));
    expect(state.textController.text, contains('[stopped by the user]'));
    expect(await events(tester), 0);
    commands.runs.last.finish('a.txt');
    await settle(tester);
    expect(state.textController.text, startsWith('```console\n\$ ls\na.txt'));
    expect(state.textController.text, contains('\$ serve\n'));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a result waits until the next command is given up', (tester) async {
    await pump(tester);
    await enter(tester, '!serve');
    await enter(tester, '!ls');
    commands.runs.single.finish('up');
    await settle(tester);
    expect(state.textController.text, '!ls');
    state.textController.text = 'ls';
    await settle(tester);
    expect(state.textController.text, startsWith('```console\n\$ serve\nup'));
    expect(state.textController.text, endsWith('\n\nls'));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('what comes while a message is being sent is not lost with it', (tester) async {
    final naming = Completer<void>();
    await pump(tester, beforeFirstMessage: (_) => naming.future);
    await enter(tester, '!serve');
    await enter(tester, 'look at this');
    commands.runs.single.finish('up');
    await settle(tester);
    expect(state.textController.text, 'look at this');
    naming.complete();
    await settle(tester);
    expect(state.textController.text, startsWith('```console\n\$ serve\nup'));
    expect(state.textController.text, isNot(contains('look at this')));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('goes on while another chat is shown; its output waits for this one', (tester) async {
    await pump(tester);
    await enter(tester, '!serve');
    state.textController.text = 'why?';
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    expect(commands.runs.single.isStopped, isFalse);
    commands.runs.single.finish('up');
    await settle(tester);

    await show(tester);
    expect(state.textController.text, startsWith('```console\n\$ serve\nup'));
    expect(state.textController.text, endsWith('\n\nwhy?'));
    await disposeTestApp(tester, dependencies);
  });

  Future<void> searchEarlier(WidgetTester tester, String words) async {
    final database = dependencies.database;
    await tester.runAsync(
      () => database
          .into(database.sessionEventsTable)
          .insert(
            SessionEventsTableCompanion.insert(
              sessionId: chatId,
              seq: 1,
              origin: 'user',
              kind: 'prompt',
              payload: '{"prompt":[{"type":"text","text":"ask why"}]}',
            ),
          ),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await settle(tester);
    state.textController.text = words;
    await settle(tester);
    expect(find.byType(HistorySuggestions), findsOneWidget);
  }

  testWidgets('its output waits while the messages sent before are searched', (tester) async {
    await pump(tester);
    await enter(tester, '!serve');
    await searchEarlier(tester, 'ask');
    commands.runs.single.finish('up');
    await settle(tester);
    expect(state.textController.text, 'ask');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(state.textController.text, startsWith('```console\n\$ serve\nup'));
    expect(state.textController.text, endsWith('\n\nask why'));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the search closes when the message is sent', (tester) async {
    await pump(tester);
    await searchEarlier(tester, 'ask');
    await tester.runAsync(state.send);
    await settle(tester);
    expect(find.byType(HistorySuggestions), findsNothing);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('ends when its chat is deleted', (tester) async {
    await pump(tester);
    await enter(tester, '!serve');
    dependencies.chatQueues.discard(chatId);
    await settle(tester);
    expect(commands.runs.single.isStopped, isTrue);
    await disposeTestApp(tester, dependencies);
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
