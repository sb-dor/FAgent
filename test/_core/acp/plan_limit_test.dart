import 'package:flutter_code_agent/_core/acp/plan_limit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  int seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;
  final now = DateTime(2026, 12, 31, 3, 20);

  Map<String, Object?> update(Map<String, Object?> info) => <String, Object?>{
    'sessionUpdate': 'usage_update',
    '_meta': <String, Object?>{'_claude/rateLimit': info},
  };

  test('reads every window the agent reports', () {
    final limits = planLimitsOf(
      update(<String, Object?>{
        'status': 'allowed',
        'resetsAt': seconds(DateTime(2026, 12, 31, 5)),
        'rateLimitType': 'five_hour',
        'unifiedWindows': <String, Object?>{
          'five_hour': <String, Object?>{
            'utilization': 0.28,
            'resetsAt': seconds(DateTime(2026, 12, 31, 5)),
            'status': 'allowed',
          },
          'seven_day': <String, Object?>{
            'utilization': 1,
            'resetsAt': seconds(DateTime(2027, 1, 3, 17)),
            'status': 'rejected',
          },
        },
      }),
    );
    expect(limits, <PlanLimit>[
      PlanLimit(window: 'five_hour', used: 0.28, endsAt: DateTime(2026, 12, 31, 5)),
      PlanLimit(window: 'seven_day', used: 1, endsAt: DateTime(2027, 1, 3, 17), isReached: true),
    ]);
  });

  test('reads a report of one window, and none of other updates', () {
    expect(
      planLimitsOf(
        update(<String, Object?>{
          'status': 'rejected',
          'resetsAt': seconds(DateTime(2026, 12, 31, 5)),
          'rateLimitType': 'seven_day_opus',
        }),
      ),
      <PlanLimit>[
        PlanLimit(
          window: 'seven_day_opus',
          endsAt: DateTime(2026, 12, 31, 5),
          isReached: true,
          stopsAgent: true,
        ),
      ],
    );
    expect(planLimitsOf(update(<String, Object?>{'status': 'allowed'})), isEmpty);
    expect(planLimitsOf(update(<String, Object?>{'unifiedWindows': 3, 'resetsAt': 'x'})), isEmpty);
    expect(planLimitsOf(<String, Object?>{'sessionUpdate': 'usage_update'}), isEmpty);
  });

  test('the window that stops the agent now is marked', () {
    final limits = planLimitsOf(
      update(<String, Object?>{
        'status': 'rejected',
        'resetsAt': seconds(DateTime(2026, 12, 31, 5)),
        'rateLimitType': 'five_hour',
        'unifiedWindows': <String, Object?>{
          'five_hour': <String, Object?>{'resetsAt': seconds(DateTime(2026, 12, 31, 5))},
          'seven_day_overage_included': <String, Object?>{
            'resetsAt': seconds(DateTime(2027, 1, 3)),
            'status': 'rejected',
          },
        },
      }),
    );
    expect(limits.map((l) => (l.isReached, l.stopsAgent)), <(bool, bool)>[
      (true, true),
      (true, false),
    ]);
    expect(
      planLimitEnd(
        "You've hit your limit",
        const <String, Object?>{'errorKind': 'rate_limit'},
        reported: limits,
        now: now,
      ),
      DateTime(2026, 12, 31, 5),
    );
  });

  group('the end of the limit that stopped a turn', () {
    const claude = <String, Object?>{'errorKind': 'rate_limit'};
    DateTime? end(
      String message, {
      Object? data = claude,
      List<PlanLimit> reported = const <PlanLimit>[],
    }) => planLimitEnd(message, data, reported: reported, now: now);

    test('the time the agent reported wins', () {
      final reported = <PlanLimit>[
        PlanLimit(window: 'five_hour', endsAt: DateTime(2026, 12, 31, 5, 10), isReached: true),
        PlanLimit(window: 'seven_day', endsAt: DateTime(2027, 1, 3), used: 0.3),
      ];
      expect(
        end("You've hit your limit · resets 5am", reported: reported),
        DateTime(2026, 12, 31, 5, 10),
      );
      // An old report says nothing of this turn.
      expect(
        planLimitEnd(
          "You've hit your limit · resets 2pm",
          claude,
          reported: reported,
          now: DateTime(2026, 12, 31, 12),
        ),
        DateTime(2026, 12, 31, 14),
      );
    });

    test('else the time in the text', () {
      expect(end("You've hit your limit · resets 5am (Asia/Dushanbe)"), DateTime(2026, 12, 31, 5));
      expect(end("You've hit your limit · resets 5:30pm"), DateTime(2026, 12, 31, 17, 30));
      expect(end("You've hit your limit · resets 12am"), DateTime(2027));
      // Passed today: tomorrow.
      expect(end("You've hit your limit · resets 2am"), DateTime(2027, 1, 1, 2));
      expect(end("You've hit your weekly limit · resets Jan 3, 5pm"), DateTime(2027, 1, 3, 17));
      expect(end("You've hit your weekly limit · resets Jan 3 at 5pm"), DateTime(2027, 1, 3, 17));
    });

    test('a time that has just passed is the one that is meant', () {
      DateTime? endAt(String text, DateTime now, [List<PlanLimit> reported = const []]) =>
          planLimitEnd(text, claude, reported: reported, now: now);
      final five = DateTime(2026, 12, 31, 5);
      expect(endAt('resets 5am', five.add(const Duration(seconds: 10))), five);
      expect(endAt('resets 5am', five.add(const Duration(hours: 1))), DateTime(2027, 1, 1, 5));
      expect(endAt('resets 11:58pm', DateTime(2027, 1, 1, 0, 1)), DateTime(2026, 12, 31, 23, 58));
      final third = DateTime(2027, 1, 3, 17);
      expect(endAt('resets Jan 3, 5pm', third.add(const Duration(seconds: 10))), third);
      expect(
        endAt('hit your limit', five.add(const Duration(minutes: 2)), <PlanLimit>[
          PlanLimit(window: 'five_hour', endsAt: five, isReached: true),
        ]),
        five,
      );
    });

    test('of Codex too, which says it in the data', () {
      const data = <String, Object?>{
        'message': "You've hit your usage limit. Upgrade to Pro or try again at 3:05 PM.",
        'codexErrorInfo': 'usageLimitExceeded',
      };
      expect(end('Internal error', data: data), DateTime(2026, 12, 31, 15, 5));
      expect(
        end(
          'Internal error',
          data: <String, Object?>{...data, 'message': 'Try again at Jan 2nd, 2027 9:41 AM.'},
        ),
        DateTime(2027, 1, 2, 9, 41),
      );
    });

    test('nothing for other failures, or when nobody knows', () {
      expect(end('The build resets 5am', data: null), isNull);
      expect(end('API Error: 429 Too many requests'), isNull);
      expect(end("You've hit your limit · resets 45pm"), isNull);
      expect(end("You've hit your limit · resets Foo 3, 5pm"), isNull);
    });
  });
}
