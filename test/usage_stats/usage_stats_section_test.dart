import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_code_agent/usage_stats/data/usage_stats_repository.dart';
import 'package:flutter_code_agent/usage_stats/models/usage_stats.dart';
import 'package:flutter_code_agent/usage_stats/widgets/usage_chart.dart';
import 'package:flutter_code_agent/usage_stats/widgets/usage_stats_config_widget.dart';
import 'package:flutter_code_agent/usage_stats/widgets/usage_stats_section.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_app.dart';

class _Repository implements IUsageStatsRepository {
  _Repository(this.answer);

  List<TurnRecord> Function() answer;

  @override
  Future<List<TurnRecord>> turns({required DateTime since}) async => answer();
}

TurnRecord turn(DateTime at, int total, {int cached = 0}) => TurnRecord(
  at: at,
  projectId: 1,
  project: 'shop',
  usage: TurnUsage(input: total - cached, output: 0, total: total, cachedRead: cached),
);

void main() {
  Future<void> open(WidgetTester tester, _Repository repository) async {
    await tester.pumpWidget(
      testApp(UsageStatsConfigWidget(repository: repository, child: const UsageStatsSection())),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('the total, a bar for each day with its numbers, the projects', (tester) async {
    final now = DateTime.now();
    await open(
      tester,
      _Repository(
        () => <TurnRecord>[
          turn(now, 12000, cached: 9000),
          turn(DateTime(now.year, now.month, now.day - 20), 3000),
        ],
      ),
    );
    expect(find.text('15K'), findsNWidgets(2));
    expect(find.textContaining('9K'), findsOneWidget);
    expect(find.text('shop'), findsOneWidget);
    expect(find.byType(UsageBar), findsNWidgets(30));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(UsageBar).last));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('12K'), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();

    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    expect(find.byType(UsageBar), findsNWidgets(7));
    expect(find.text('15K'), findsNothing);
    expect(find.text('12K'), findsNWidgets(2));
  });

  testWidgets('a small day beside a large one still has a bar', (tester) async {
    final now = DateTime.now();
    await open(
      tester,
      _Repository(
        () => <TurnRecord>[
          turn(now, 40000000),
          turn(DateTime(now.year, now.month, now.day - 1), 20),
        ],
      ),
    );
    final bar = find.descendant(
      of: find.byType(UsageBar).at(28),
      matching: find.byType(DecoratedBox),
    );
    expect(tester.getSize(bar).height, 2);
  });

  testWidgets('nothing was used', (tester) async {
    await open(tester, _Repository(() => const <TurnRecord>[]));
    expect(find.byType(UsageBar), findsNothing);
    expect(find.text('No agent has reported tokens in this time.'), findsOneWidget);
  });

  testWidgets('an error can be tried again', (tester) async {
    final repository = _Repository(() => throw StateError('locked'));
    await open(tester, repository);
    expect(find.byType(UsageBar), findsNothing);
    repository.answer = () => <TurnRecord>[turn(DateTime.now(), 500)];
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(UsageBar), findsNWidgets(30));
  });
}
