import 'package:flutter_code_agent/_core/acp/app_tool_permission.dart';
import 'package:flutter_code_agent/_core/widget/diff_view.dart';
import 'package:flutter_code_agent/chat/models/app_action.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/permission_request/widgets/permission_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

PermissionItem _item({PermissionState state = PermissionState.pending, String? selected}) =>
    PermissionItem(
      0,
      requestId: 'claude#1#7',
      title: 'Run flutter test',
      command: 'flutter test',
      options: const <PermissionOptionView>[
        PermissionOptionView(optionId: 'allow-once', name: 'Yes', kind: 'allow_once'),
        PermissionOptionView(optionId: 'reject', name: 'No', kind: 'reject_once'),
      ],
      state: state,
      selectedOptionId: selected,
    );

PermissionItem _full({String? command, List<ToolDiffContent> diffs = const <ToolDiffContent>[]}) =>
    PermissionItem(
      0,
      requestId: 'claude#1#8',
      title: 'Agent wording',
      command: command,
      diffs: diffs,
      options: const <PermissionOptionView>[
        PermissionOptionView(
          optionId: 'always',
          name: 'Always in this project',
          kind: 'allow_always',
        ),
        PermissionOptionView(optionId: 'once', name: 'Allow', kind: 'allow_once'),
        PermissionOptionView(optionId: 'no', name: 'Reject', kind: 'reject_once'),
        PermissionOptionView(optionId: 'never', name: 'Never', kind: 'reject_always'),
      ],
    );

void main() {
  testWidgets('a command request asks to run the command', (tester) async {
    final answers = <String>[];
    await tester.pumpWidget(
      testApp(
        PermissionCard(
          item: _full(command: 'dart run build_runner build'),
          onAnswer: answers.add,
          keyboardTarget: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Run this command?'), findsOneWidget);
    expect(find.text('Agent wording'), findsNothing);
    final block = tester.widget<EditableText>(
      find.descendant(of: find.byType(SelectableText), matching: find.byType(EditableText)),
    );
    expect(block.style.fontFamily, contains('JetBrainsMono'));

    // Order: allow once, allow always, reject once, other options.
    final buttons = tester.widgetList<ButtonStyleButton>(
      find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    expect(buttons.map((b) => b.runtimeType.toString()), <String>[
      'FilledButton',
      'OutlinedButton',
      'OutlinedButton',
      'TextButton',
    ]);
    expect(
      tester.getTopLeft(find.widgetWithText(FilledButton, 'Allow')).dx,
      lessThan(tester.getTopLeft(find.widgetWithText(OutlinedButton, 'Always in this project')).dx),
    );
    expect(
      tester.getTopLeft(find.widgetWithText(OutlinedButton, 'Always in this project')).dx,
      lessThan(tester.getTopLeft(find.widgetWithText(OutlinedButton, 'Reject')).dx),
    );
    expect(
      find.descendant(of: find.byType(FilledButton), matching: find.text('↵')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(OutlinedButton, 'Reject'),
        matching: find.text('Esc'),
      ),
      findsOneWidget,
    );
    expect(find.text('↵'), findsOneWidget);
    expect(find.text('Esc'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Never'));
    expect(answers, <String>['never']);
  });

  testWidgets('an edit request asks to apply the edits', (tester) async {
    await tester.pumpWidget(
      testApp(
        PermissionCard(
          item: _full(
            diffs: const <ToolDiffContent>[
              ToolDiffContent(path: 'lib/a.dart', oldText: 'a', newText: 'b'),
            ],
          ),
          onAnswer: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Apply these edits?'), findsOneWidget);
    expect(find.byType(DiffView), findsOneWidget);
  });

  testWidgets('a request without command or diff shows the agent title', (tester) async {
    await tester.pumpWidget(testApp(PermissionCard(item: _full(), onAnswer: (_) {})));
    await tester.pumpAndSettle();

    expect(find.text('Agent wording'), findsOneWidget);
  });

  testWidgets('reject and say declines through its own callback', (tester) async {
    var said = 0;
    final answers = <String>[];
    await tester.pumpWidget(
      testApp(
        PermissionCard(
          item: _full(command: 'ls'),
          onAnswer: answers.add,
          onRejectAndSay: () => said++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Reject and say…'));
    expect(said, 1);
    expect(answers, isEmpty);
  });

  testWidgets('without reject_once there is no reject and say', (tester) async {
    await tester.pumpWidget(
      testApp(
        PermissionCard(
          item: const PermissionItem(
            0,
            requestId: 'r',
            title: 't',
            command: 'ls',
            options: <PermissionOptionView>[
              PermissionOptionView(optionId: 'a', name: 'Allow', kind: 'allow_once'),
              PermissionOptionView(optionId: 'n', name: 'Never', kind: 'reject_always'),
            ],
          ),
          onAnswer: (_) {},
          onRejectAndSay: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Reject and say…'), findsNothing);
  });

  testWidgets('a card that the keys do not answer shows no hints', (tester) async {
    await tester.pumpWidget(
      testApp(
        PermissionCard(
          item: _full(command: 'ls'),
          onAnswer: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('↵'), findsNothing);
    expect(find.text('Esc'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Allow'), findsOneWidget);
  });

  testWidgets('without allow_once no button shows the Enter hint', (tester) async {
    await tester.pumpWidget(
      testApp(
        PermissionCard(
          item: const PermissionItem(
            0,
            requestId: 'r',
            title: 't',
            command: 'ls',
            options: <PermissionOptionView>[
              PermissionOptionView(optionId: 'a', name: 'Always', kind: 'allow_always'),
              PermissionOptionView(optionId: 'n', name: 'No', kind: 'reject_once'),
            ],
          ),
          onAnswer: (_) {},
          keyboardTarget: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('↵'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.text('Esc'), findsOneWidget);
  });

  testWidgets('with allow_once and allow_always only allow_once has the Enter hint', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        PermissionCard(
          item: _full(command: 'ls'),
          onAnswer: (_) {},
          keyboardTarget: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('↵'), findsOneWidget);
    expect(
      find.descendant(of: find.widgetWithText(FilledButton, 'Allow'), matching: find.text('↵')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(OutlinedButton, 'Always in this project'),
        matching: find.text('↵'),
      ),
      findsNothing,
    );
  });

  testWidgets('without the callback there is no reject and say', (tester) async {
    await tester.pumpWidget(
      testApp(
        PermissionCard(
          item: _full(command: 'ls'),
          onAnswer: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Reject and say…'), findsNothing);
  });

  testWidgets('an answered request has no reject and say', (tester) async {
    await tester.pumpWidget(
      testApp(
        PermissionCard(
          item: _item(state: PermissionState.selected, selected: 'reject'),
          onAnswer: (_) {},
          onRejectAndSay: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Reject and say…'), findsNothing);
  });

  testWidgets('a pending request offers the agent options', (tester) async {
    final answers = <String>[];
    await tester.pumpWidget(testApp(PermissionCard(item: _item(), onAnswer: answers.add)));
    await tester.pumpAndSettle();

    expect(find.text(r'$ flutter test'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Yes'));
    await tester.tap(find.widgetWithText(OutlinedButton, 'No'));
    expect(answers, <String>['allow-once', 'reject']);
  });

  testWidgets('an answered request shows the decision and no buttons', (tester) async {
    await tester.pumpWidget(
      testApp(
        PermissionCard(
          item: _item(state: PermissionState.selected, selected: 'reject'),
          onAnswer: (_) {},
        ),
        locale: const Locale('ru'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FilledButton), findsNothing);
    expect(find.text('Отклонено · No'), findsOneWidget);
  });

  testWidgets('a stale request explains why it cannot be answered', (tester) async {
    await tester.pumpWidget(
      testApp(
        PermissionCard(
          item: _item(state: PermissionState.stale),
          onAnswer: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Expired'), findsOneWidget);
  });

  group('an action in the running app', () {
    Future<void> show(
      WidgetTester tester,
      AppAction action, {
      Locale locale = const Locale('en'),
    }) async {
      await tester.pumpWidget(
        testApp(
          PermissionCard(
            item: PermissionItem(
              0,
              requestId: 'codex#1#9',
              title: 'mcp.flutter_code_agent.tap',
              action: action,
              options: const <PermissionOptionView>[
                PermissionOptionView(optionId: 'allow_once', name: 'Allow', kind: 'allow_once'),
                PermissionOptionView(
                  optionId: allowInChatOption,
                  name: 'Always in this chat',
                  kind: 'allow_always',
                ),
                PermissionOptionView(optionId: 'cancel', name: 'Cancel', kind: 'reject_once'),
              ],
            ),
            onAnswer: (_) {},
          ),
          locale: locale,
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final (action, title) in const <(AppAction, String)>[
      (AppAction(tool: 'tap', target: 'Pay'), 'Tap “Pay” in the running app?'),
      (AppAction(tool: 'tap'), 'Tap in the running app?'),
      (AppAction(tool: 'enter_text', text: 'Ann'), 'Type into the running app?'),
      (AppAction(tool: 'tap', point: '10,20'), 'Tap the point 10,20 in the running app?'),
      (
        AppAction(tool: 'enter_text', target: 'Name', text: 'Ann'),
        'Type into “Name” in the running app?',
      ),
      (AppAction(tool: 'scroll', direction: 'down'), 'Scroll the running app?'),
      (
        AppAction(tool: 'scroll', direction: 'down', until: 'Item 9'),
        'Scroll the running app to “Item 9”?',
      ),
    ]) {
      testWidgets('$action is named in words', (tester) async {
        await show(tester, action);

        expect(find.text(title), findsOneWidget);
        expect(find.textContaining('mcp.'), findsNothing);
        expect(find.textContaining('tapping, typing and scrolling'), findsOneWidget);
      });
    }

    testWidgets('typing shows the text, and that it is sent', (tester) async {
      await show(
        tester,
        const AppAction(tool: 'enter_text', target: 'Name', text: 'Ann', submit: true),
      );

      expect(find.text('Ann'), findsOneWidget);
      expect(find.textContaining('action key'), findsOneWidget);
    });

    testWidgets('a point says what was there, or that it is not known', (tester) async {
      await show(tester, const AppAction(tool: 'tap', point: '10,20', target: 'Pay'));
      expect(find.text('“Pay” was there when the agent last looked.'), findsOneWidget);

      await show(tester, const AppAction(tool: 'tap', point: '10,20'));
      expect(find.text('Flarness does not know what is there.'), findsOneWidget);
    });

    testWidgets('clearing a field says so', (tester) async {
      await show(tester, const AppAction(tool: 'enter_text', target: 'Name', text: ''));

      expect(find.text('Clear “Name” in the running app?'), findsOneWidget);
    });

    testWidgets('in Russian', (tester) async {
      await show(
        tester,
        const AppAction(tool: 'tap', target: 'Оплатить'),
        locale: const Locale('ru'),
      );

      expect(find.text('Нажать «Оплатить» в запущенном приложении?'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Всегда в этом чате'), findsOneWidget);
    });
  });
}
