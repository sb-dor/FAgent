import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/chat/models/chat_usage.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_code_agent/chat/widgets/chat_usage_meter.dart';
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
      tester.pumpWidget(testApp(Center(child: ChatUsageMeter(usage: usage)), locale: locale));

  String tooltip(WidgetTester tester) => tester.widget<Tooltip>(find.byType(Tooltip)).message!;

  testWidgets('shows the context and puts tokens and cost in the tooltip', (tester) async {
    await pump(tester, usage);

    expect(find.text('46.8K / 1M'), findsOneWidget);
    expect(
      tooltip(tester),
      'Context: 46.8K of 1M (5%)\n'
      'Tokens in this chat: 39.6K\n'
      'Input 1.2K · cache 38K · output 340\n'
      'Reasoning: 90\n'
      'Cost: \$0.09\n'
      'As the agent reported them',
    );
  });

  testWidgets('speaks Russian', (tester) async {
    await pump(tester, usage, locale: const Locale('ru'));

    expect(tooltip(tester), startsWith('Контекст: '));
    expect(tooltip(tester), contains('Стоимость: '));
  });

  testWidgets('without a context window it shows the tokens alone', (tester) async {
    await pump(tester, const ChatUsage(tokens: TurnUsage(input: 900, output: 100, total: 1000)));

    expect(find.text('1K'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tooltip(tester), isNot(contains('Cost')));
  });

  testWidgets('warns when the context is nearly full', (tester) async {
    await pump(tester, const ChatUsage(contextUsed: 850, contextSize: 1000));

    final context = tester.element(find.byType(ChatUsageMeter));
    expect(
      tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).color,
      context.colors.warn,
    );
  });

  testWidgets('shows nothing when the agent reported nothing', (tester) async {
    await pump(tester, ChatUsage.empty);

    expect(find.byType(Tooltip), findsNothing);
  });
}
