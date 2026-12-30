import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/widget/diff_view.dart';
import 'package:flutter_code_agent/change_comments/widgets/controllers/change_comments_draft.dart';
import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:flutter_code_agent/changes_pane/models/changes_entry.dart';
import 'package:flutter_code_agent/changes_pane/widgets/changes_view.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  const path = '/p/lib/cart.dart';
  const other = '/p/lib/menu.dart';
  late ChangeCommentsDraft comments;
  late int sent;
  TestGesture? mouse;

  setUp(() {
    mouse = null;
    comments = ChangeCommentsDraft();
    sent = 0;
  });
  tearDown(() => comments.dispose());

  ChangedFile file(String path, List<(String?, String)> diffs) => ChangedFile(
    path: path,
    status: 'modified',
    diffs: <ToolDiffContent>[
      for (final (before, after) in diffs)
        ToolDiffContent(path: path, oldText: before, newText: after),
    ],
  );

  Future<void> pump(
    WidgetTester tester, {
    List<(String?, String)> diffs = const <(String?, String)>[('one\ntwo', 'one\nthree')],
    bool commentable = true,
  }) => tester.pumpWidget(
    testApp(
      ChangesView(
        entries: mergeChanges(
          <ChangedFile>[
            file(path, diffs),
            file(other, const <(String?, String)>[(null, 'new')]),
          ],
          null,
          projectRoot: '/p',
        ),
        projectRoot: '/p',
        selectedPath: path,
        onSelect: (_) {},
        onOpenFile: (_) {},
        comments: commentable ? comments : null,
        onSendComments: () => sent++,
      ),
    ),
  );

  Future<void> hover(WidgetTester tester, String line) async {
    if (mouse == null) {
      mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse!.removePointer);
      await mouse!.addPointer(location: Offset.zero);
    }
    await mouse!.moveTo(tester.getCenter(find.text(line).first));
    await tester.pump();
  }

  Future<void> comment(WidgetTester tester, String line, String text) async {
    await hover(tester, line);
    await tester.tap(find.byTooltip('Comment on this line'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), text);
  }

  testWidgets('a click beside a line opens a field below it, Enter adds the comment', (
    tester,
  ) async {
    useDesktopView(tester);
    await pump(tester);
    expect(find.byTooltip('Comment on this line'), findsNothing);

    await comment(tester, '-two', 'Keep it');
    expect(
      tester.getTopLeft(find.byType(TextField)).dy,
      greaterThan(tester.getBottomLeft(find.text('-two')).dy),
    );
    expect(
      tester.getBottomLeft(find.byType(TextField)).dy,
      lessThan(tester.getTopLeft(find.text('+three')).dy),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(find.byType(TextField), findsNothing);
    expect(find.text('Keep it'), findsOneWidget);
    expect(comments.comments.single.excerpt.join('|'), ' one|-two');
    expect(find.text('1 comment'), findsOneWidget);
  });

  testWidgets('Escape closes the field and adds nothing', (tester) async {
    useDesktopView(tester);
    await pump(tester);
    await comment(tester, '-two', 'Keep it');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(find.byType(TextField), findsNothing);
    expect(comments.comments, isEmpty);
  });

  testWidgets('a comment is changed and deleted', (tester) async {
    useDesktopView(tester);
    await pump(tester);
    await comment(tester, '+three', 'Four');
    await tester.tap(find.text('Add comment'));
    await tester.pump();

    await tester.tap(find.byTooltip('Edit comment'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Five');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('Five'), findsOneWidget);
    expect(find.text('Four'), findsNothing);

    await tester.tap(find.byTooltip('Delete comment'));
    await tester.pump();
    expect(find.text('Five'), findsNothing);
    expect(find.text('To the message'), findsNothing);
  });

  testWidgets('the list counts the comments of a file, the bar hands them over', (tester) async {
    useDesktopView(tester);
    await pump(tester);
    await comment(tester, '-two', 'A');
    await comment(tester, '+three', 'B');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(find.byIcon(Icons.mode_comment_outlined), findsOneWidget);
    expect(find.text('2 comments'), findsOneWidget);
    await tester.tap(find.text('To the message'));
    expect(sent, 1);
  });

  testWidgets('a comment stays when its change is another one now', (tester) async {
    useDesktopView(tester);
    await pump(tester);
    await comment(tester, '+three', 'Why?');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await pump(tester, diffs: const <(String?, String)>[('one\ntwo', 'one\nfour')]);
    await tester.pump();

    expect(find.text('Why?'), findsOneWidget);
    expect(find.text('The line has changed since'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Why?')).dy,
      lessThan(tester.getTopLeft(find.byType(DiffView)).dy),
    );
  });

  testWidgets('the same change made twice has its own comments', (tester) async {
    useDesktopView(tester);
    await pump(tester, diffs: const <(String?, String)>[('a', 'b'), ('b', 'a'), ('a', 'b')]);
    await comment(tester, '+b', 'First');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(find.text('First'), findsOneWidget);
  });

  testWidgets('without a chat there is nothing to comment', (tester) async {
    useDesktopView(tester);
    await pump(tester, commentable: false);
    await hover(tester, '-two');

    expect(find.byTooltip('Comment on this line'), findsNothing);
  });

  testWidgets('the button and the field stay in sight when long lines are scrolled', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final long = 'one ${'long ' * 40}';
    await pump(tester, diffs: <(String?, String)>[('two', long)]);
    final code = find.ancestor(
      of: find.text('-two'),
      matching: find.byWidgetPredicate(
        (widget) => widget is SingleChildScrollView && widget.scrollDirection == Axis.horizontal,
      ),
    );
    final seen = tester.getRect(code);
    tester.widget<SingleChildScrollView>(code).controller!.jumpTo(600);
    await tester.pump();
    expect(tester.getRect(find.text('-two')).right, lessThan(seen.left));
    // Every line is as wide as the longest, so its color does not end before.
    await hover(tester, '+$long');
    await mouse!.moveTo(Offset(seen.center.dx, tester.getCenter(find.text('-two')).dy));
    await tester.pump();

    final button = find.byTooltip('Comment on this line');
    expect(seen.contains(tester.getCenter(button)), isTrue);
    await tester.tap(button);
    await tester.pump();
    expect(tester.getRect(find.byType(TextField)).left, greaterThanOrEqualTo(seen.left));
    expect(tester.getRect(find.byType(TextField)).right, lessThanOrEqualTo(seen.right));
    await tester.enterText(find.byType(TextField), 'Shorter');
    await tester.tap(find.text('Add comment'));
    await tester.pump();
    expect(comments.comments.single.excerpt.single.text, 'two');
  });

  testWidgets('a narrow pane does not overflow', (tester) async {
    tester.view
      ..physicalSize = const Size(340, 500)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, diffs: <(String?, String)>[('one', 'one ${'long ' * 40}')]);
    await comment(tester, '-one', 'word ' * 60);
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
