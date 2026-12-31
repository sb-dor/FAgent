import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/plan_limit.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';

/// {@template usage_cost}
/// What a chat cost, as the agent reported it.
/// {@endtemplate}
@immutable
final class UsageCost {
  /// {@macro usage_cost}
  const UsageCost({required this.amount, required this.currency});

  /// The amount in [currency].
  final double amount;

  /// ISO 4217 code (`USD`).
  final String currency;

  @override
  bool operator ==(Object other) =>
      other is UsageCost && other.amount == amount && other.currency == currency;

  @override
  int get hashCode => Object.hash(amount, currency);
}

/// {@template chat_usage}
/// How much of the context a chat fills, the tokens of its turns and what it cost.
///
/// Every part is what the agent reported; a part the agent does not report is `null` (only
/// Claude reports a cost).
/// {@endtemplate}
@immutable
final class ChatUsage {
  /// {@macro chat_usage}
  const ChatUsage({
    this.contextUsed,
    this.contextSize,
    this.tokens,
    this.cost,
    this.limits = const <PlanLimit>[],
  });

  /// Nothing reported.
  static const ChatUsage empty = ChatUsage();

  /// Folds a chat journal: the context of the latest `usage_update`, the sum of the `usage` of
  /// every turn end, the cost, and the latest report of each limit of the plan.
  ///
  /// The cost an agent reports is its total so far, and a new agent process (the chat reopened
  /// with `session/load`) counts from zero again: a total lower than the one before starts a
  /// new count, which is added to the previous one.
  static ChatUsage fold(Iterable<SessionEvent> events) {
    int? used;
    int? size;
    TurnUsage? tokens;
    String? currency;
    var counted = 0.0;
    double? current;
    final limits = <String, PlanLimit>{};
    for (final event in events.toList()..sort((a, b) => a.seq.compareTo(b.seq))) {
      final payload = event.payload;
      if (event.kind == SessionEventKind.system) {
        if (payload['type'] != 'turn_end') continue;
        if (TurnUsage.fromJson(payload['usage']) case final turn?) {
          tokens = tokens == null ? turn : tokens + turn;
        }
        continue;
      }
      if (event.kind != 'usage_update') continue;
      final update = switch (payload['params']) {
        {'update': final Map<Object?, Object?> update} => update,
        _ => null,
      };
      if (update == null) continue;
      for (final limit in planLimitsOf(update.cast())) {
        limits[limit.window] = limit;
      }
      if ((update['used'], update['size']) case (final num u, final num s)) {
        used = u.toInt();
        size = s.toInt();
      }
      if (update['cost'] case {'amount': final num amount, 'currency': final String code}) {
        final value = amount.toDouble();
        if (code != currency) {
          currency = code;
          counted = 0;
        } else if (current != null && value < current) {
          counted += current;
        }
        current = value;
      }
    }
    return ChatUsage(
      contextUsed: used,
      contextSize: size,
      tokens: tokens,
      cost: currency == null || current == null
          ? null
          : UsageCost(amount: counted + current, currency: currency),
      limits: limits.values.toList(),
    );
  }

  /// Tokens in the context now.
  final int? contextUsed;

  /// The size of the context window.
  final int? contextSize;

  /// The tokens of all turns that reported theirs.
  final TurnUsage? tokens;

  /// The cost of the chat.
  final UsageCost? cost;

  /// The limits of the user's plan, also those that are over by now.
  final List<PlanLimit> limits;

  /// The part of the context window in use, from 0; `null` without both numbers.
  double? get contextFraction => switch ((contextUsed, contextSize)) {
    (final int used, final int size) when size > 0 => used / size,
    _ => null,
  };

  /// Nothing was reported.
  bool get isEmpty => contextFraction == null && tokens == null && cost == null;

  @override
  bool operator ==(Object other) =>
      other is ChatUsage &&
      other.contextUsed == contextUsed &&
      other.contextSize == contextSize &&
      other.tokens == tokens &&
      other.cost == cost &&
      listEquals(other.limits, limits);

  @override
  int get hashCode => Object.hash(contextUsed, contextSize, tokens, cost, Object.hashAll(limits));
}
