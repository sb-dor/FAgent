import 'package:flutter/gestures.dart';
import 'package:flutter_code_agent/_core/acp/plan_limit.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/chat/models/chat_usage.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_code_agent/chat/widgets/chat_usage_meter.dart';
import 'package:flutter_code_agent/chat/widgets/usage_details.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  const usage = ChatUsage(
    contextUsed: 46829,
    contextSize: 1000000,
    tokens: TurnUsage(input: 1200, output: 340, cachedRead: 38000, thought: 90, total: 39630),
    cost: UsageCost(amount: 0.0946, currency: 'USD'),
  );

  Future<void> pump(WidgetTester tester, ChatUsage usage, {Locale locale = const Locale('en')}) =>
      tester.pumpWidget(
        testApp(
          Center(child: ChatUsageMeter(usage: usage)),
          locale: locale,
        ),
      );

  Future<void> hover(WidgetTester tester) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: tester.getCenter(find.byType(ChatUsageMeter)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  String row(WidgetTester tester, String label) {
    final row = find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
    final texts = tester.widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)));
    return texts.map((text) => text.data).join(' ');
  }

  testWidgets('shows the share of the context window', (tester) async {
    await pump(tester, usage);

    expect(find.text('5%'), findsOneWidget);
    expect(find.bySemanticsLabel('46.8K of 1M tokens'), findsOneWidget);
  });

  testWidgets('hovering shows what is left of the plan', (tester) async {
    final now = DateTime.now();
    await pump(
      tester,
      ChatUsage(
        contextUsed: 1,
        contextSize: 10,
        limits: <PlanLimit>[
          PlanLimit(window: 'five_hour', used: 0.28, endsAt: now.add(const Duration(hours: 1))),
          PlanLimit(window: 'seven_day', used: 0.96, endsAt: now.add(const Duration(days: 3))),
          // Over, said without a number, or one nobody knows here.
          PlanLimit(window: 'seven_day_opus', used: 0.5, endsAt: DateTime(2020)),
          PlanLimit(window: 'seven_day_sonnet', endsAt: now.add(const Duration(days: 3))),
          PlanLimit(window: 'overage', used: 0.1, endsAt: now.add(const Duration(days: 3))),
        ],
      ),
    );
    await hover(tester);

    expect(find.text('PLAN LIMITS'), findsOneWidget);
    expect(row(tester, '5 hours'), '5 hours 28%');
    expect(row(tester, 'Week'), 'Week 96%');
    expect(find.textContaining('Resets'), findsNWidgets(2));
    expect(find.textContaining('Week,'), findsNothing);
    final context = tester.element(find.text('96%'));
    expect(tester.widget<Text>(find.text('96%')).style?.color, context.colors.danger);
    expect(tester.widget<Text>(find.text('28%')).style?.color, context.colors.text);
  });

  testWidgets('no title of limits that are over', (tester) async {
    await pump(
      tester,
      ChatUsage(
        contextUsed: 1,
        contextSize: 10,
        limits: <PlanLimit>[PlanLimit(window: 'five_hour', used: 0.5, endsAt: DateTime(2020))],
      ),
    );
    await hover(tester);
    expect(find.text('PLAN LIMITS'), findsNothing);
  });

  testWidgets('hovering shows the context, the tokens and the cost', (tester) async {
    await pump(tester, usage);
    await hover(tester);

    expect(find.byType(UsageDetails), findsOneWidget);
    expect(find.text('46.8K of 1M tokens'), findsOneWidget);
    expect(row(tester, 'Input'), 'Input 1.2K');
    expect(row(tester, 'Cache read'), 'Cache read 38K');
    expect(find.text('Cache write'), findsNothing);
    expect(row(tester, 'Output'), 'Output 340');
    expect(row(tester, 'Reasoning'), 'Reasoning 90');
    expect(row(tester, 'Total'), 'Total 39.6K');
    expect(row(tester, 'Cost'), r'Cost $0.09');
  });

  testWidgets('speaks Russian', (tester) async {
    await pump(tester, usage, locale: const Locale('ru'));
    await hover(tester);

    expect(find.text('Окно контекста'), findsOneWidget);
    expect(find.text('В ЭТОМ ЧАТЕ'), findsOneWidget);
    expect(find.text('Стоимость'), findsOneWidget);
  });

  testWidgets('a tiny share is less than one percent, not zero', (tester) async {
    await pump(tester, const ChatUsage(contextUsed: 3000, contextSize: 1000000));

    expect(find.text('<1%'), findsOneWidget);
  });

  testWidgets('without a context window it shows the tokens alone', (tester) async {
    await pump(tester, const ChatUsage(tokens: TurnUsage(input: 900, output: 100, total: 1000)));

    expect(find.text('1K'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await hover(tester);
    expect(find.text('Context window'), findsNothing);
    expect(find.text('Cost'), findsNothing);
  });

  testWidgets('warns when the context is nearly full', (tester) async {
    await pump(tester, const ChatUsage(contextUsed: 850, contextSize: 1000));

    final context = tester.element(find.byType(ChatUsageMeter));
    expect(
      tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).color,
      context.colors.warn,
    );
    expect(tester.widget<Text>(find.text('85%')).style?.color, context.colors.warn);
  });

  testWidgets('shows nothing when the agent reported nothing', (tester) async {
    await pump(tester, ChatUsage.empty);

    expect(find.byType(Tooltip), findsNothing);
  });
}
