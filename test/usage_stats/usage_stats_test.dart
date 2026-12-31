import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_code_agent/usage_stats/models/usage_stats.dart';
import 'package:flutter_test/flutter_test.dart';

TurnRecord turn(DateTime at, int total, {String project = 'shop', int cached = 0}) => TurnRecord(
  at: at,
  projectId: project.hashCode,
  project: project,
  usage: TurnUsage(input: total - cached, output: 0, total: total, cachedRead: cached),
);

void main() {
  final now = DateTime(2026, 3, 2, 15);

  test('every day of the period, the oldest first, also the empty ones', () {
    final stats = UsageStats.of(
      <TurnRecord>[
        turn(DateTime(2026, 3, 2, 0, 1), 10, cached: 4),
        turn(DateTime(2026, 3, 2, 14), 20),
        turn(DateTime(2026, 2, 28, 23, 59), 5),
        // The day before the first one.
        turn(DateTime(2026, 2, 23, 23, 59), 1000),
      ],
      days: 7,
      now: now,
    );
    expect(stats.days.map((day) => day.date), <DateTime>[
      for (var i = 0; i < 7; i++) DateTime(2026, 2, 24 + i),
    ]);
    expect(stats.days.map((day) => day.usage?.total), <int?>[null, null, null, null, 5, null, 30]);
    expect(stats.days.last.turns, 2);
    expect((stats.total?.total, stats.total?.cachedRead, stats.turns), (35, 4, 3));
  });

  test('the projects, the largest first', () {
    final stats = UsageStats.of(
      <TurnRecord>[turn(now, 10), turn(now, 50, project: 'blog'), turn(now, 20)],
      days: 7,
      now: now,
    );
    expect(stats.projects.map((p) => (p.name, p.usage.total)), <(String, int)>[
      ('blog', 50),
      ('shop', 30),
    ]);
  });

  test('nothing in the period', () {
    final stats = UsageStats.of(const <TurnRecord>[], days: 30, now: now);
    expect(stats.total, isNull);
    expect(stats.days, hasLength(30));
    expect(stats.projects, isEmpty);
  });

  test('the top of the scale is a round number', () {
    expect(scaleTop(0), 1);
    expect(scaleTop(7), 10);
    expect(scaleTop(10), 10);
    expect(scaleTop(11), 20);
    expect(scaleTop(134000), 200000);
    expect(scaleTop(300000), 500000);
  });
}
