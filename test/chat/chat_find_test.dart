import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/widget/app_markdown.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/feed_grouping.dart';
import 'package:flutter_code_agent/chat/models/feed_match.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/chat/widgets/chat_feed.dart';
import 'package:flutter_code_agent/chat/widgets/chat_find_bar.dart';
import 'package:flutter_code_agent/chat/widgets/controllers/chat_find_data_controller.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

ToolCallItem _call(
  int seq,
  String title, {
  String kind = 'execute',
  String? path,
  String? parent,
}) => ToolCallItem(
  seq,
  toolCallId: 't$seq',
  title: title,
  kind: kind,
  status: 'completed',
  locations: <String>[?path],
  parentToolCallId: parent,
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('findInFeed', () {
    List<int> seqs(List<ChatItem> items, String query) => <int>[
      for (final match in findInFeed(groupFeed(items), query, projectRoot: '/home/me/shop'))
        match.seq,
    ];

    test('the newest first, in any case and alphabet', () {
      const items = <ChatItem>[
        UserMessageItem(1, text: 'Почини Корзину'),
        AgentMessageItem(2, text: 'The cart is fixed'),
        AgentMessageItem(3, text: 'корзина готова'),
      ];
      expect(seqs(items, 'корзин'), <int>[3, 1]);
      expect(seqs(items, 'CART'), <int>[2]);
      expect(seqs(items, 'menu'), isEmpty);
      expect(seqs(items, ''), isEmpty);
    });

    test('tool calls by title and by path inside the project, and the plan', () {
      final items = <ChatItem>[
        _call(1, 'flutter test'),
        _call(
          2,
          'Write /home/me/shop/lib/cart.dart',
          kind: 'edit',
          path: '/home/me/shop/lib/cart.dart',
        ),
        const PlanItem(
          3,
          entries: <PlanEntry>[PlanEntry(content: 'Add tests', status: 'pending')],
        ),
      ];
      expect(seqs(items, 'test'), <int>[3, 1]);
      expect(seqs(items, 'lib/cart'), <int>[2]);
      // Nobody sees the folder of the project in the feed.
      expect(seqs(items, 'home'), isEmpty);
    });

    test('not thoughts and the output of tools', () {
      const items = <ChatItem>[
        AgentThoughtItem(1, text: 'the cart'),
        ToolCallItem(2, toolCallId: 't', title: 'ls', rawOutput: 'cart.dart'),
      ];
      expect(seqs(items, 'cart'), isEmpty);
    });

    test('calls folded into one row are one match, on that row', () {
      final items = <ChatItem>[
        _call(1, 'Read a.dart', kind: 'read', path: '/home/me/shop/a.dart'),
        _call(2, 'Read a_test.dart', kind: 'read', path: '/home/me/shop/a_test.dart'),
        _call(3, 'Task'),
        _call(4, 'grep a.dart', parent: 't3'),
      ];
      expect(seqs(items, 'a.dart'), <int>[3, 1]);
      expect(seqs(items, 'a_test'), <int>[1]);
    });

    test('says where in a long message it is', () {
      final items = <ChatItem>[AgentMessageItem(1, text: '${'x' * 80}cart${'x' * 16}')];
      expect(findInFeed(groupFeed(items), 'cart').single.position, closeTo(0.8, 0.001));
    });
  });

  group('ChatFindDataController', () {
    late ChatFindDataController find;
    late List<ChatItem> items;
    setUp(() {
      items = <ChatItem>[for (var i = 1; i <= 3; i++) AgentMessageItem(i, text: 'cart $i')];
      find = ChatFindDataController(entries: () => groupFeed(items));
    });
    tearDown(() => find.dispose());

    test('goes back in time and round', () {
      find
        ..open()
        ..search('cart');
      expect((find.index, find.matches.length, find.current?.seq), (0, 3, 3));
      find.next();
      expect(find.current?.seq, 2);
      find
        ..next()
        ..next();
      expect(find.current?.seq, 3);
      find.previous();
      expect(find.current?.seq, 1);
    });

    test('stays on its match when the chat goes on', () {
      find
        ..open()
        ..search('cart')
        ..next();
      final jumps = find.jumps;
      items = <ChatItem>[...items, const AgentMessageItem(9, text: 'a cart again')];
      find.refresh();
      expect((find.index, find.matches.length, find.current?.seq), (2, 4, 2));
      // The feed is not moved under the user.
      expect(find.jumps, jumps);
    });

    test('closed it finds nothing, open again it has the last text', () {
      find
        ..open()
        ..search('cart')
        ..close();
      expect(find.current, isNull);
      find.open();
      expect(find.query, 'cart');
      expect(find.current?.seq, 3);
    });
  });

  testWidgets('the feed goes to a row far up, and back', (tester) async {
    tester.view
      ..physicalSize = const Size(900, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dependencies = testDependencies();
    final items = <ChatItem>[
      for (var i = 0; i < 300; i++)
        AgentMessageItem(i, text: List<String>.filled(1 + i % 7, 'message $i').join('\n\n')),
    ];
    Widget feed(FeedMatch? marked, int jump) => testApp(
      ChatFeed(items: items, onAnswerPermission: (_, _) {}, marked: marked, jump: jump),
      dependencies: dependencies,
    );
    await tester.pumpWidget(feed(null, 0));
    expect(find.text('message 299'), findsWidgets);

    Future<void> goTo(int seq, int jump) async {
      await tester.pumpWidget(feed(FeedMatch(seq), jump));
      await tester.pumpAndSettle();
      final row = tester.getRect(
        find.ancestor(of: find.text('message $seq').first, matching: find.byType(AppMarkdown)),
      );
      expect(row.top, greaterThanOrEqualTo(0));
      expect(row.bottom, lessThanOrEqualTo(600));
    }

    await goTo(4, 1);
    await goTo(150, 2);
    await goTo(297, 3);
  });

  testWidgets('⌘F finds in the open chat, Esc gives the caret back', (tester) async {
    tester.view
      ..physicalSize = const Size(900, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dependencies = testDependencies();
    final database = dependencies.database;
    final (projectId, chat) = (await tester.runAsync(() async {
      final projectId = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      final chat = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));
      for (final (seq, text) in <String>[
        'Fix the cart',
        'Fix the menu',
        'The cart again',
      ].indexed) {
        await database
            .into(database.sessionEventsTable)
            .insert(
              SessionEventsTableCompanion.insert(
                sessionId: chat,
                seq: seq + 1,
                origin: 'user',
                kind: 'prompt',
                payload: '{"prompt":[{"type":"text","text":"$text"}]}',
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
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Fix the menu', findRichText: true), findsOneWidget);
    expect(find.byType(ChatFindBar), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await tester.pumpAndSettle();
    final field = find.descendant(of: find.byType(ChatFindBar), matching: find.byType(TextField));
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);

    await tester.enterText(field, 'cart');
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    FeedMatch? marked() => tester.widget<ChatFeed>(find.byType(ChatFeed)).marked;
    expect(marked()?.seq, 3);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('2/2'), findsOneWidget);
    expect(marked()?.seq, 1);

    await tester.enterText(field, 'nothing');
    await tester.pumpAndSettle();
    expect(find.text('No results'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ChatFindBar), findsNothing);
    expect(marked(), isNull);
    final state = tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget));
    expect(state.composerFocus.hasFocus, isTrue);
    await disposeTestApp(tester, dependencies);
  });
}
