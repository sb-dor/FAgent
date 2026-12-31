import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/feed_match.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/chat/widgets/chat_feed.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  final lines = List<String>.generate(12, (i) => 'line $i').join('\n\n');
  late GlobalKey<ChatFeedState> key;
  setUp(() => key = GlobalKey<ChatFeedState>());

  Widget feed(List<ChatItem> items) =>
      testApp(ChatFeed(key: key, items: items, onAnswerPermission: (_, _) {}));

  List<ChatItem> chat(int turns) => <ChatItem>[
    for (var i = 0; i < turns; i++) ...<ChatItem>[
      UserMessageItem(i * 2, text: 'ask $i'),
      AgentMessageItem(i * 2 + 1, text: lines),
    ],
  ];

  final toEnd = find.byTooltip('To the end');
  final dot = find.byKey(const ValueKey<String>('feed-news'));

  Future<void> scrollUp(WidgetTester tester, double by) async {
    await tester.drag(find.byType(ChatFeed), Offset(0, by));
    await tester.pumpAndSettle();
  }

  testWidgets('what the user reads stays in place while an answer grows below', (tester) async {
    useDesktopView(tester);
    await tester.pumpWidget(feed(chat(8)));
    await scrollUp(tester, 1500);
    final row = find.textContaining('ask ').first;
    final before = tester.getTopLeft(row).dy;
    expect(before, inInclusiveRange(0, 800));

    final grown = <ChatItem>[
      ...chat(8).take(15),
      AgentMessageItem(15, text: '$lines\n\nmore\n\nand more'),
    ];
    await tester.pumpWidget(feed(grown));
    expect(tester.getTopLeft(row).dy, moreOrLessEquals(before));

    await tester.pumpWidget(feed(<ChatItem>[...grown, const UserMessageItem(16, text: 'queued')]));
    expect(tester.getTopLeft(row).dy, moreOrLessEquals(before));
  });

  testWidgets('a button leads back to the end, with a dot when something came', (tester) async {
    useDesktopView(tester);
    await tester.pumpWidget(feed(chat(8)));
    await tester.pumpAndSettle();
    expect(toEnd, findsNothing);

    await scrollUp(tester, 1500);
    expect(toEnd, findsOneWidget);
    expect(dot, findsNothing);

    await tester.pumpWidget(feed(<ChatItem>[...chat(8), const AgentMessageItem(20, text: 'new')]));
    await tester.pumpAndSettle();
    expect(dot, findsOneWidget);

    await tester.tap(toEnd);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('new')).dy, inInclusiveRange(740, 800));
    expect(toEnd, findsNothing);
  });

  testWidgets('an answer that grows is something new too', (tester) async {
    useDesktopView(tester);
    await tester.pumpWidget(feed(chat(8)));
    await scrollUp(tester, 1500);
    await tester.pumpWidget(feed(chat(8)));
    await tester.pumpAndSettle();
    expect(dot, findsNothing);
    await tester.pumpWidget(
      feed(<ChatItem>[...chat(8).take(15), AgentMessageItem(15, text: '$lines more')]),
    );
    await tester.pumpAndSettle();
    expect(dot, findsOneWidget);
  });

  testWidgets('it appears also when the answer pushed the end away', (tester) async {
    useDesktopView(tester);
    await tester.pumpWidget(feed(chat(8)));
    await scrollUp(tester, 60);
    expect(toEnd, findsNothing);
    await tester.pumpWidget(feed(<ChatItem>[...chat(8), AgentMessageItem(20, text: lines)]));
    await tester.pumpAndSettle();
    expect(toEnd, findsOneWidget);
  });

  testWidgets('goes to the messages of the user, one by one, and to the end', (tester) async {
    useDesktopView(tester);
    await tester.pumpWidget(feed(chat(30)));
    await tester.pumpAndSettle();
    Future<void> go(int step) async {
      key.currentState!.goToPrompt(step);
      await tester.pumpAndSettle();
    }

    double topOf(int i) => tester.getTopLeft(find.text('ask $i')).dy;

    await go(-1);
    final first = List<int>.generate(
      30,
      (i) => i,
    ).firstWhere((i) => find.text('ask $i').evaluate().isNotEmpty && topOf(i) > 0);
    expect(first, inInclusiveRange(25, 28));
    expect(topOf(first), lessThan(40));
    await go(-1);
    expect(topOf(first - 1), lessThan(40));
    await go(-1);
    expect(topOf(first - 2), lessThan(40));
    await go(1);
    expect(topOf(first - 1), lessThan(40));

    // From the middle of an answer: to the question above it.
    await scrollUp(tester, -200);
    await go(-1);
    expect(topOf(first - 1), inInclusiveRange(0, 40));

    for (var i = 0; i < 40; i++) {
      await go(-1);
    }
    expect(topOf(0), inInclusiveRange(0, 40));
    for (var i = 0; i < 40; i++) {
      await go(1);
    }
    expect(toEnd, findsNothing);
  });

  testWidgets('from the end also after a click in an old message', (tester) async {
    useDesktopView(tester);
    await tester.pumpWidget(feed(chat(30)));
    await tester.pumpAndSettle();
    for (var i = 0; i < 15; i++) {
      key.currentState!.goToPrompt(-1);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('line 3').first);
    await tester.pumpAndSettle();
    key.currentState!.goToEnd();
    await tester.pumpAndSettle();
    key.currentState!.goToPrompt(-1);
    await tester.pumpAndSettle();
    final shown = <int>[
      for (var i = 0; i < 30; i++)
        if (find.text('ask $i').hitTestable().evaluate().isNotEmpty) i,
    ];
    expect(shown, isNotEmpty);
    expect(shown.first, greaterThan(24));
  });

  testWidgets('a search that is closed on the way stops there', (tester) async {
    useDesktopView(tester);
    final items = chat(60);
    Widget found(FeedMatch? marked, int jump) => testApp(
      ChatFeed(key: key, items: items, onAnswerPermission: (_, _) {}, marked: marked, jump: jump),
    );
    await tester.pumpWidget(found(null, 0));
    await tester.pumpAndSettle();
    await tester.pumpWidget(found(const FeedMatch(2), 1));
    await tester.pump();
    await tester.pump();
    await tester.pumpWidget(found(null, 1));
    await tester.pump();
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final there = position.pixels;
    expect(there, greaterThan(0));
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      expect(position.pixels, there);
    }
  });

  testWidgets('⌥↑ and ⌥↓ go to the messages, unless one is being written; a sent one shows', (
    tester,
  ) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    useDesktopView(tester);
    final dependencies = testDependencies();
    final database = dependencies.database;
    final (projectId, chat) = (await tester.runAsync(() async {
      final projectId = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      final chat = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));
      for (var i = 0; i < 40; i++) {
        await database
            .into(database.sessionEventsTable)
            .insert(
              SessionEventsTableCompanion.insert(
                sessionId: chat,
                seq: i + 1,
                origin: 'user',
                kind: 'prompt',
                payload: '{"prompt":[{"type":"text","text":"ask $i"}]}',
              ),
            );
      }
      return (projectId, chat);
    }))!;
    await tester.pumpWidget(
      testApp(
        dependencies: dependencies,
        withSettings: true,
        ChatConfigWidget(
          sessionId: chat,
          project: Project(
            id: projectId,
            path: '/tmp',
            name: 'p',
            isFlutter: false,
            trustedAt: DateTime(2026),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.alt);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.alt);
      await settle();
    }

    await settle();
    final state = tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget));
    state.composerFocus.requestFocus();
    await settle();
    expect(toEnd, findsNothing);

    state.textController.text = 'half a message';
    for (var i = 0; i < 5; i++) {
      await press(LogicalKeyboardKey.arrowUp);
    }
    expect(toEnd, findsNothing);

    state.textController.clear();
    for (var i = 0; i < 5; i++) {
      await press(LogicalKeyboardKey.arrowUp);
    }
    expect(toEnd, findsOneWidget);

    // ⌃R finds one of them, whichever is in sight.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await settle();
    expect(find.byType(ListTile), findsNWidgets(8));
    state.textController.text = 'ask 17';
    await settle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle();
    expect(state.textController.text, 'ask 17');
    expect(find.byType(ListTile), findsNothing);

    state.textController.text = 'and now';
    await tester.runAsync(state.send);
    await settle();
    expect(toEnd, findsNothing);
    await disposeTestApp(tester, dependencies);
  });
}
