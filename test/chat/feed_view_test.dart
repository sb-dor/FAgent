import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/widgets/chat_feed.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_app.dart';

const List<ChatItem> _items = <ChatItem>[
  UserMessageItem(0, text: 'Fix it'),
  AgentThoughtItem(1, text: 'It is the sum'),
  ToolCallItem(2, toolCallId: 'a', title: 'Read a', kind: 'read', status: 'completed'),
  ToolCallItem(3, toolCallId: 'b', title: 'Read b', kind: 'read', status: 'completed'),
  ToolCallItem(
    4,
    toolCallId: 'c',
    title: 'flutter test',
    kind: 'execute',
    status: 'completed',
    rawOutput: 'All tests passed',
  ),
  ToolCallItem(5, toolCallId: 'd', title: 'Look around', kind: 'think', status: 'completed'),
  ToolCallItem(
    6,
    toolCallId: 'e',
    title: 'grep cart',
    kind: 'search',
    status: 'completed',
    parentToolCallId: 'd',
  ),
  AgentMessageItem(7, text: 'Fixed'),
];

void main() {
  // Every test builds its own in-memory database.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Finder text(String text) => find.textContaining(text, findRichText: true);

  testWidgets('the feed shows as much as the settings say', (tester) async {
    useDesktopView(tester);
    final dependencies = testDependencies();
    await tester.pumpWidget(
      testApp(
        ChatFeed(items: _items, onAnswerPermission: (_, _) {}),
        dependencies: dependencies,
        withSettings: true,
      ),
    );
    await tester.pump();
    Future<void> show(FeedView view) async {
      AppSettingsConfigInhWidget.of(tester.element(find.byType(ChatFeed))).controller
          .update((settings) => settings.copyWith(feedView: view));
      await tester.pumpAndSettle();
    }

    expect(text('Read 2 files'), findsOneWidget);
    expect(text('All tests passed'), findsNothing);

    await show(FeedView.everything);
    expect(text('Read 2 files'), findsNothing);
    expect(text('Read b'), findsOneWidget);
    expect(text('It is the sum'), findsOneWidget);
    expect(text('All tests passed'), findsOneWidget);
    expect(text('grep cart'), findsOneWidget);

    await show(FeedView.answers);
    expect(text('Fix it'), findsOneWidget);
    expect(text('Fixed'), findsOneWidget);
    expect(text('flutter test'), findsNothing);
    await tester.tap(find.text('6 steps'));
    await tester.pumpAndSettle();
    expect(text('flutter test'), findsOneWidget);
    expect(text('Read 2 files'), findsOneWidget);
    // Its rows are closed, as in the normal view.
    expect(text('All tests passed'), findsNothing);

    await show(FeedView.normal);
    expect(text('It is the sum'), findsNothing);
    expect(text('flutter test'), findsOneWidget);
    expect(text('All tests passed'), findsNothing);
    await disposeTestApp(tester, dependencies);
  });
}
