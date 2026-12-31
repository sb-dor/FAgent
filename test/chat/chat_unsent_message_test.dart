import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/prompt_sending/controller/prompt_sending_controller.dart';
import 'package:flutter_code_agent/prompt_sending/models/composer_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Until the agent took the message or did not.
  Future<void> answered(WidgetTester tester, ChatConfigWidgetState chat) async {
    bool isOnItsWay() => chat.promptController.isProcessing || chat.queueController.state.sending;
    for (var i = 0; i < 50 && isOnItsWay(); i++) {
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
    }
  }

  /// A chat whose agent cannot start.
  Future<ChatConfigWidgetState> pumpChat(WidgetTester tester) async {
    final dependencies = testDependencies();
    addTearDown(dependencies.database.close);
    final database = dependencies.database;
    late int project;
    late int chat;
    await tester.runAsync(() async {
      project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      chat = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: project, agentId: 'claude'));
    });
    await tester.pumpWidget(
      testApp(
        dependencies: dependencies,
        ChatConfigWidget(
          sessionId: chat,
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
    await tester.runAsync(() => dependencies.agentHub.session(chat));
    await settle(tester);
    return tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget));
  }

  testWidgets('a message the agent never got comes back into the field', (tester) async {
    final chat = await pumpChat(tester);
    await tester.enterText(find.byType(TextField), 'a long description');
    chat.files.value = const <ComposerFile>[ComposerFile(path: '/tmp/a.txt')];
    await tester.runAsync(chat.send);
    await answered(tester, chat);

    expect(chat.promptController.state, isA<PromptSending$ErrorState>());
    expect(chat.textController.text, 'a long description');
    expect(chat.files.value, const <ComposerFile>[ComposerFile(path: '/tmp/a.txt')]);
    await tester.pump(const Duration(seconds: 20));
  });

  for (final queued in const <bool>[false, true]) {
    testWidgets('what is typed while a message is prepared stays: queued $queued', (tester) async {
      final chat = await pumpChat(tester);
      await tester.enterText(find.byType(TextField), 'the first');
      await tester.runAsync(() async {
        final sent = queued ? chat.queue() : chat.send();
        chat.textController.text = 'the first and the next';
        await sent;
      });
      expect(chat.textController.text, 'and the next');
      await answered(tester, chat);
    });
  }

  testWidgets('it waits in the queue when the field has something else by then', (tester) async {
    final chat = await pumpChat(tester);
    await tester.enterText(find.byType(TextField), 'the first');
    // The user goes on typing as soon as the message is out of the field.
    void typeNext() {
      if (chat.textController.text.isNotEmpty) return;
      chat.textController.removeListener(typeNext);
      chat.textController.text = 'the next';
    }

    chat.textController.addListener(typeNext);
    await tester.runAsync(chat.send);
    await answered(tester, chat);

    expect(chat.textController.text, 'the next');
    expect(chat.queueController.state.items.single.text, 'the first');
    expect(chat.queueController.state.paused, isTrue);
    await tester.pump(const Duration(seconds: 20));
  });
}
