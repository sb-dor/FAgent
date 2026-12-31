import 'package:flutter_code_agent/_core/acp/plan_limit.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/chat/models/chat_usage.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_test/flutter_test.dart';

SessionEvent _usageUpdate(
  int seq, {
  required int used,
  required int size,
  num? cost,
  Map<String, Object?>? limit,
}) => SessionEvent(
  seq: seq,
  origin: SessionEventOrigin.agent,
  kind: 'usage_update',
  payload: <String, Object?>{
    'method': 'session/update',
    'params': <String, Object?>{
      'sessionId': 's',
      'update': <String, Object?>{
        'sessionUpdate': 'usage_update',
        'used': used,
        'size': size,
        if (cost != null) 'cost': <String, Object?>{'amount': cost, 'currency': 'USD'},
        if (limit != null) '_meta': <String, Object?>{'_claude/rateLimit': limit},
      },
    },
  },
  createdAt: DateTime(2026),
);

SessionEvent _turnEnd(int seq, [Map<String, Object?>? usage]) => SessionEvent(
  seq: seq,
  origin: SessionEventOrigin.app,
  kind: SessionEventKind.system,
  payload: <String, Object?>{'type': 'turn_end', 'stopReason': 'end_turn', 'usage': ?usage},
  createdAt: DateTime(2026),
);

void main() {
  group('TurnUsage.fromJson', () {
    test('reads the counts the adapters send', () {
      expect(
        TurnUsage.fromJson(<String, Object?>{
          'inputTokens': 1200,
          'outputTokens': 340,
          'cachedReadTokens': 38000,
          'cachedWriteTokens': 500,
          'thoughtTokens': 90,
          'totalTokens': 40040,
        }),
        const TurnUsage(
          input: 1200,
          output: 340,
          cachedRead: 38000,
          cachedWrite: 500,
          thought: 90,
          total: 40040,
        ),
      );
    });

    test('without totalTokens the total is the sum of input, output and cache', () {
      expect(
        TurnUsage.fromJson(<String, Object?>{
          'inputTokens': 10,
          'outputTokens': 5,
          'cachedReadTokens': 100,
        })?.total,
        115,
      );
    });

    test('a turn of no tokens (Gemini answers a slash command with zeros) is none', () {
      expect(
        TurnUsage.fromJson(<String, Object?>{
          'inputTokens': 0,
          'outputTokens': 0,
          'totalTokens': 0,
        }),
        isNull,
      );
    });

    test('anything but an object of counts is none', () {
      expect(TurnUsage.fromJson(null), isNull);
      expect(TurnUsage.fromJson('12'), isNull);
      expect(TurnUsage.fromJson(<String, Object?>{'inputTokens': 'many'}), isNull);
    });
  });

  group('ChatUsage.fold', () {
    test('a chat without usage reports nothing', () {
      final usage = ChatUsage.fold(<SessionEvent>[_turnEnd(0)]);

      expect(usage.isEmpty, isTrue);
      expect(usage.contextFraction, isNull);
    });

    test('the context is the latest usage_update, in journal order', () {
      final usage = ChatUsage.fold(<SessionEvent>[
        _usageUpdate(2, used: 46829, size: 1000000),
        _usageUpdate(1, used: 39175, size: 1000000),
      ]);

      expect(usage.contextUsed, 46829);
      expect(usage.contextSize, 1000000);
      expect(usage.contextFraction, closeTo(0.0468, 0.0001));
    });

    test('the limits of the plan are the latest of each window', () {
      Map<String, Object?> limit(String window, double used, DateTime end) => <String, Object?>{
        'status': 'allowed',
        'rateLimitType': window,
        'utilization': used,
        'resetsAt': end.millisecondsSinceEpoch ~/ 1000,
      };
      final usage = ChatUsage.fold(<SessionEvent>[
        _usageUpdate(1, used: 1, size: 10, limit: limit('five_hour', 0.2, DateTime(2026, 1, 1, 5))),
        _usageUpdate(2, used: 1, size: 10, limit: limit('seven_day', 0.5, DateTime(2026, 1, 7))),
        _usageUpdate(3, used: 1, size: 10, limit: limit('five_hour', 0.4, DateTime(2026, 1, 1, 5))),
        _usageUpdate(4, used: 2, size: 10),
      ]);
      expect(usage.limits, <PlanLimit>[
        PlanLimit(window: 'five_hour', used: 0.4, endsAt: DateTime(2026, 1, 1, 5)),
        PlanLimit(window: 'seven_day', used: 0.5, endsAt: DateTime(2026, 1, 7)),
      ]);
    });

    test('a zero context size gives no fraction', () {
      expect(
        ChatUsage.fold(<SessionEvent>[_usageUpdate(0, used: 10, size: 0)]).contextFraction,
        isNull,
      );
    });

    test('the tokens are the sum of the turns', () {
      final usage = ChatUsage.fold(<SessionEvent>[
        _turnEnd(0, <String, Object?>{'inputTokens': 100, 'outputTokens': 20, 'totalTokens': 120}),
        _turnEnd(1),
        _turnEnd(2, <String, Object?>{
          'inputTokens': 50,
          'outputTokens': 10,
          'cachedReadTokens': 900,
          'totalTokens': 960,
        }),
      ]);

      expect(usage.tokens, const TurnUsage(input: 150, output: 30, cachedRead: 900, total: 1080));
    });

    test('the cost is the agent total, and a restarted agent adds to it', () {
      // Claude reports the cost of its process so far; after the app reopens the chat
      // (session/load in a new process) it counts from zero again.
      final usage = ChatUsage.fold(<SessionEvent>[
        _usageUpdate(0, used: 1, size: 10, cost: 0.05),
        _usageUpdate(1, used: 1, size: 10),
        _usageUpdate(2, used: 1, size: 10, cost: 0.09),
        _usageUpdate(3, used: 1, size: 10, cost: 0.02),
        _usageUpdate(4, used: 1, size: 10, cost: 0.03),
      ]);

      expect(usage.cost?.currency, 'USD');
      expect(usage.cost?.amount, closeTo(0.12, 1e-9));
    });

    test('an agent that reports no cost has none', () {
      expect(ChatUsage.fold(<SessionEvent>[_usageUpdate(0, used: 1, size: 10)]).cost, isNull);
    });
  });
}
