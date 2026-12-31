import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/constant/chat_constants.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/chat_draft/widgets/aside_bar.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/prompt_sending/models/composer_file.dart';
import 'package:flutter_code_agent/shell_command/controller/shell_command_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late Dependencies dependencies;
  late int project;
  late int first;
  late int second;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<ChatConfigWidgetState> show(WidgetTester tester, int sessionId) async {
    await tester.pumpWidget(
      testApp(
        dependencies: dependencies,
        ChatConfigWidget(
          key: ValueKey<int>(sessionId),
          sessionId: sessionId,
          project: Project(
            id: project,
            path: '/tmp',
            name: 'p',
            isFlutter: false,
            trustedAt: DateTime(2026),
          ),
        ),
      ),
    );
    await tester.runAsync(() => dependencies.agentHub.session(sessionId));
    await settle(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    return tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget));
  }

  Future<void> setUpChats(WidgetTester tester) async {
    dependencies = testDependencies();
    addTearDown(dependencies.database.close);
    final database = dependencies.database;
    await tester.runAsync(() async {
      project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      Future<int> chat() => database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: project, agentId: 'claude'));
      first = await chat();
      second = await chat();
    });
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey modifier,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(modifier);
    await settle(tester);
  }

  Future<void> controlS(WidgetTester tester) =>
      press(tester, LogicalKeyboardKey.control, LogicalKeyboardKey.keyS);

  testWidgets('⌃S puts a message aside; it comes back after the next one', (tester) async {
    await setUpChats(tester);
    final chat = await show(tester, first);
    await controlS(tester);
    expect(find.byType(AsideBar), findsNothing);

    const file = ComposerFile(path: '/tmp/a.txt');
    chat.files.value = const <ComposerFile>[file];
    await tester.enterText(find.byType(TextField), 'a long plan');
    await controlS(tester);
    expect(chat.textController.text, isEmpty);
    expect(chat.files.value, isEmpty);
    expect(find.text('a long plan'), findsOneWidget);
    final note = tester.getRect(
      find.descendant(of: find.byType(AsideBar), matching: find.byType(DecoratedBox)).first,
    );
    expect(note.width, lessThanOrEqualTo(kChatColumnWidth));
    expect(note.left, greaterThanOrEqualTo(24));

    (await tester.runAsync(() => dependencies.agentHub.session(first)))!.status.value =
        SessionStatus.running;
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'a quick question');
    await press(tester, LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.enter);
    expect(chat.queueController.state.items.single.text, 'a quick question');
    expect(chat.textController.text, 'a long plan');
    expect(chat.files.value, const <ComposerFile>[file]);
    expect(find.byType(AsideBar), findsNothing);
  });

  testWidgets('a second Enter does nothing to the message that came back', (tester) async {
    await setUpChats(tester);
    final chat = await show(tester, first);
    (await tester.runAsync(() => dependencies.agentHub.session(first)))!.status.value =
        SessionStatus.running;
    await settle(tester);
    for (final kept in const <String>['a half-written plan', '!rm -rf build']) {
      await tester.enterText(find.byType(TextField), kept);
      await controlS(tester);
      await tester.enterText(find.byType(TextField), 'quick');
      await press(tester, LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.enter);
      expect(chat.textController.text, kept);
      await press(tester, LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(chat.textController.text, kept);
      expect(chat.queueController.state.items.single.text, 'quick');
      expect(chat.commandController.state, isA<ShellCommand$InitialState>());
      chat.removeQueued(0);
      chat.textController.clear();
    }

    // It can be sent once the user had the time to see it.
    await tester.enterText(find.byType(TextField), 'a plan');
    await controlS(tester);
    await tester.enterText(find.byType(TextField), 'quick');
    await press(tester, LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.enter);
    await tester.pump(const Duration(seconds: 1));
    await press(tester, LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.enter);
    expect(chat.queueController.state.items.map((item) => item.text), <String>['quick', 'a plan']);
  });

  testWidgets('a message sent while the one before is still on its way waits for it', (
    tester,
  ) async {
    await setUpChats(tester);
    final chat = await show(tester, first);
    chat.promptController.send(first, 'one');
    await tester.enterText(find.byType(TextField), 'two');
    await tester.runAsync(chat.send);
    expect(chat.textController.text, isEmpty);
    final live = (await tester.runAsync(() => dependencies.agentHub.session(first)))!;
    expect(live.lastPrompt, <Object?>[
      <String, Object?>{'type': 'text', 'text': 'two'},
    ]);
    await tester.pump(const Duration(seconds: 20));
    await settle(tester);
  });

  testWidgets('a queued message does not join the one that stands in the field', (tester) async {
    await setUpChats(tester);
    final chat = await show(tester, first);
    (await tester.runAsync(() => dependencies.agentHub.session(first)))!.status.value =
        SessionStatus.running;
    await settle(tester);
    for (final text in const <String>['quick', 'second']) {
      await tester.enterText(find.byType(TextField), text);
      await press(tester, LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.enter);
    }
    await tester.enterText(find.byType(TextField), 'a plan');
    chat.editQueued(0);
    await settle(tester);
    expect((chat.textController.text, chat.aside.value?.text), ('quick', 'a plan'));

    // No place is left: it stays in the queue.
    chat.editQueued(0);
    await settle(tester);
    expect((chat.textController.text, chat.aside.value?.text), ('quick', 'a plan'));
    expect(chat.queueController.state.items.single.text, 'second');
    expect(find.textContaining('Send or clear'), findsOneWidget);
  });

  testWidgets('two messages change places; the one aside waits in its chat', (tester) async {
    await setUpChats(tester);
    var chat = await show(tester, first);
    await tester.enterText(find.byType(TextField), 'one');
    await controlS(tester);
    await tester.enterText(find.byType(TextField), 'two');
    await tester.tap(find.text('Bring back'));
    await settle(tester);
    expect((chat.textController.text, chat.aside.value?.text), ('one', 'two'));

    chat = await show(tester, second);
    expect(find.byType(AsideBar), findsNothing);
    chat = await show(tester, first);
    expect((chat.textController.text, chat.aside.value?.text), ('one', 'two'));
  });
}
