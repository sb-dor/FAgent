import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/widgets/chat_feed.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  final lines = List<String>.generate(12, (i) => 'line $i').join('\n\n');

  Widget feed(List<ChatItem> items) =>
      testApp(ChatFeed(items: items, onAnswerPermission: (_, _) {}));

  List<ChatItem> chat(int turns) => <ChatItem>[
    for (var i = 0; i < turns; i++) ...<ChatItem>[
      UserMessageItem(i * 2, text: 'ask $i'),
      AgentMessageItem(i * 2 + 1, text: lines),
    ],
  ];

  testWidgets('what the user reads stays in place while an answer grows below', (tester) async {
    useDesktopView(tester);
    await tester.pumpWidget(feed(chat(8)));
    await tester.drag(find.byType(ChatFeed), const Offset(0, 1500));
    await tester.pumpAndSettle();
    final row = find.textContaining('ask ').first;
    final text = (row.evaluate().single.widget as dynamic).runtimeType;
    final before = tester.getTopLeft(row).dy;
    expect(before, inInclusiveRange(0, 800), reason: '$text');
    final label = tester.widget(row);

    await tester.pumpWidget(
      feed(<ChatItem>[
        ...chat(8).take(15),
        AgentMessageItem(15, text: '$lines\n\nmore\n\nand more'),
      ]),
    );
    await tester.pump();
    expect(find.byWidget(label), anything);
    expect(tester.getTopLeft(find.textContaining('ask ').first).dy, before);

    await tester.pumpWidget(
      feed(<ChatItem>[
        ...chat(8).take(15),
        AgentMessageItem(15, text: '$lines\n\nmore\n\nand more'),
        const UserMessageItem(16, text: 'queued'),
      ]),
    );
    await tester.pump();
    expect(tester.getTopLeft(find.textContaining('ask ').first).dy, before);
  });
}
