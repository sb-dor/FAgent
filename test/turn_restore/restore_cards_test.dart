import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/widgets/chat_feed.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_app.dart';

void main() {
  const file = TurnFile(path: 'lib/a.dart', status: ' M');
  const turn = TurnFilesItem(4, files: <TurnFile>[file], root: '/p', canRestore: true);
  const restore = RestoredFilesItem(
    5,
    root: '/p',
    files: <RestoredFile>[
      RestoredFile(path: 'lib/a.dart', status: 'clean', kind: RestoreKind.revert),
      RestoredFile(path: 'lib/b.dart', status: 'clean', kind: RestoreKind.delete),
    ],
    failed: <String, String>{'lib/c.dart': 'There is a folder'},
  );

  Future<List<ChatItem>> pump(
    WidgetTester tester,
    List<ChatItem> items, {
    bool canRestore = true,
  }) async {
    useDesktopView(tester);
    final calls = <ChatItem>[];
    await tester.pumpWidget(
      testApp(
        ChatFeed(
          items: items,
          onAnswerPermission: (_, _) {},
          onRestore: calls.add,
          canRestore: canRestore,
        ),
      ),
    );
    return calls;
  }

  testWidgets('a turn with snapshots can be taken back', (tester) async {
    final calls = await pump(tester, const <ChatItem>[turn]);
    await tester.tap(find.text('Restore files to before this message'));
    expect(calls, <ChatItem>[turn]);
  });

  testWidgets('a turn without snapshots has no button', (tester) async {
    await pump(tester, const <ChatItem>[
      TurnFilesItem(4, files: <TurnFile>[file]),
    ]);
    expect(find.text('1 file changed'), findsOneWidget);
    expect(find.text('Restore files to before this message'), findsNothing);
  });

  testWidgets('the buttons wait while the agent works', (tester) async {
    final calls = await pump(tester, const <ChatItem>[turn, restore], canRestore: false);
    await tester.tap(find.text('Restore files to before this message'));
    await tester.tap(find.text('Undo'));
    expect(calls, isEmpty);
  });

  testWidgets('a restore says what came back and what did not, with Undo', (tester) async {
    final calls = await pump(tester, const <ChatItem>[restore]);
    expect(find.text('2 files restored'), findsOneWidget);
    expect(find.text('1 file could not be restored'), findsOneWidget);
    await tester.tap(find.text('2 files restored'));
    await tester.pumpAndSettle();
    expect(find.text('earlier version'), findsOneWidget);
    expect(find.text('deleted'), findsOneWidget);
    expect(find.text('lib/c.dart — There is a folder'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    expect(calls, <ChatItem>[restore]);
  });
}
