import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/widgets/chat_feed.dart';
import 'package:flutter_code_agent/chat/widgets/subagent_row.dart';
import 'package:flutter_code_agent/permission_request/widgets/permission_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

ToolCallItem _call(
  int seq,
  String title, {
  String? parent,
  String kind = 'search',
  String status = 'completed',
  List<ToolContent> content = const <ToolContent>[],
  String? rawOutput,
}) => ToolCallItem(
  seq,
  toolCallId: title,
  title: title,
  kind: kind,
  status: status,
  content: content,
  rawOutput: rawOutput,
  parentToolCallId: parent,
);

Widget _feed(List<ChatItem> items, {Locale locale = const Locale('en')}) => testApp(
  ChatFeed(items: items, onAnswerPermission: (_, _) {}),
  locale: locale,
);

void main() {
  // Every test builds its own in-memory database.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('a subagent is one row with the number of its steps; a click opens them', (
    tester,
  ) async {
    useDesktopView(tester);
    await tester.pumpWidget(
      _feed(<ChatItem>[
        _call(
          0,
          'Find usages',
          kind: 'think',
          content: const <ToolContent>[ToolTextContent('Used twice.')],
          rawOutput: 'Used twice.',
        ),
        _call(1, 'grep one', parent: 'Find usages'),
        _call(2, 'grep two', parent: 'Find usages'),
      ]),
    );

    expect(find.text('2 steps'), findsOneWidget);
    expect(find.textContaining('Find usages', findRichText: true), findsOneWidget);
    expect(find.textContaining('grep', findRichText: true), findsNothing);

    await tester.tap(find.byType(SubagentRow));
    await tester.pumpAndSettle();
    expect(find.textContaining('grep one', findRichText: true), findsOneWidget);
    expect(find.textContaining('grep two', findRichText: true), findsOneWidget);
    // The answer once, though the agent sends it as text and as the raw output.
    expect(find.text('Used twice.'), findsOneWidget);
  });

  testWidgets('a subagent in the background is still running after its call has ended', (
    tester,
  ) async {
    useDesktopView(tester);
    await tester.pumpWidget(
      _feed(<ChatItem>[
        _call(0, 'Find usages', kind: 'think'),
        _call(1, 'grep', parent: 'Find usages', status: 'in_progress'),
      ]),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('1 step'), findsOneWidget);
  });

  testWidgets('it stays open while the subagent goes on', (tester) async {
    useDesktopView(tester);
    final items = <ChatItem>[
      _call(0, 'Find usages', kind: 'think', status: 'in_progress'),
      _call(1, 'grep one', parent: 'Find usages'),
    ];
    await tester.pumpWidget(_feed(items));
    await tester.tap(find.byType(SubagentRow));
    // The running mark never settles.
    await tester.pump();

    await tester.pumpWidget(
      _feed(<ChatItem>[...items, _call(2, 'grep two', parent: 'Find usages')]),
    );
    await tester.pump();
    expect(find.textContaining('grep two', findRichText: true), findsOneWidget);
    expect(find.text('2 steps'), findsOneWidget);
  });

  testWidgets('a request of a subagent is seen without opening the row', (tester) async {
    useDesktopView(tester);
    await tester.pumpWidget(
      _feed(<ChatItem>[
        _call(0, 'Find usages', kind: 'think', status: 'in_progress'),
        _call(1, 'rm', parent: 'Find usages', status: 'pending'),
        const PermissionItem(
          2,
          requestId: 'r',
          title: 'rm',
          toolCallId: 'rm',
          options: <PermissionOptionView>[],
        ),
      ]),
    );

    expect(find.byType(PermissionCard), findsOneWidget);
  });

  testWidgets('the steps follow the Russian plural forms', (tester) async {
    useDesktopView(tester);
    for (final (count, text) in <(int, String)>[(1, '1 шаг'), (3, '3 шага'), (5, '5 шагов')]) {
      await tester.pumpWidget(
        _feed(<ChatItem>[
          _call(0, 'Find usages', kind: 'think'),
          for (var i = 1; i <= count; i++) _call(i, 'grep $i', parent: 'Find usages'),
        ], locale: const Locale('ru')),
      );
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
    }
  });
}
