import 'dart:math' as math;

import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:meta/meta.dart';

/// {@template turn_record}
/// One turn of an agent and what it used.
/// {@endtemplate}
@immutable
final class TurnRecord {
  /// {@macro turn_record}
  const TurnRecord({
    required this.at,
    required this.projectId,
    required this.project,
    required this.usage,
  });

  /// When the turn ended.
  final DateTime at;

  /// The project of the chat; for a chat in a copy, the project it is a copy of.
  final int projectId;

  /// The name of the project.
  final String project;

  /// The tokens of the turn.
  final TurnUsage usage;
}

/// The turns of one day; [usage] is `null` on a day without any.
typedef DayUsage = ({DateTime date, TurnUsage? usage, int turns});

/// What one project used.
typedef ProjectUsage = ({String name, TurnUsage usage});

/// {@template usage_stats}
/// The tokens of a number of days up to today.
/// {@endtemplate}
@immutable
final class UsageStats {
  const UsageStats._({
    required this.days,
    required this.projects,
    required this.total,
    required this.turns,
  });

  /// Adds up those of [records] that belong to the last [days] days, today included. The days are
  /// those of the local clock.
  factory UsageStats.of(Iterable<TurnRecord> records, {required int days, DateTime? now}) {
    final today = now ?? DateTime.now();
    final byDay = <DateTime, (TurnUsage, int)>{};
    final byProject = <int, ProjectUsage>{};
    final dates = <DateTime>[
      for (var i = days - 1; i >= 0; i--) DateTime(today.year, today.month, today.day - i),
    ];
    final shown = dates.toSet();
    TurnUsage? total;
    var turns = 0;
    for (final record in records) {
      final at = record.at.toLocal();
      final date = DateTime(at.year, at.month, at.day);
      if (!shown.contains(date)) continue;
      final usage = record.usage;
      byDay.update(date, (day) => (day.$1 + usage, day.$2 + 1), ifAbsent: () => (usage, 1));
      byProject.update(
        record.projectId,
        (project) => (name: project.name, usage: project.usage + usage),
        ifAbsent: () => (name: record.project, usage: usage),
      );
      total = total == null ? usage : total + usage;
      turns++;
    }
    return UsageStats._(
      days: <DayUsage>[
        for (final date in dates) (date: date, usage: byDay[date]?.$1, turns: byDay[date]?.$2 ?? 0),
      ],
      projects: byProject.values.toList()..sort((a, b) => b.usage.total.compareTo(a.usage.total)),
      total: total,
      turns: turns,
    );
  }

  /// Every day of the period, the oldest first.
  final List<DayUsage> days;

  /// The projects with a turn in the period, the largest first.
  final List<ProjectUsage> projects;

  /// The tokens of the whole period; `null` without a turn.
  final TurnUsage? total;

  /// The number of turns in the period.
  final int turns;
}

/// The top of a scale for numbers up to [max]: 1, 2 or 5 with zeros.
int scaleTop(int max) {
  if (max <= 1) return 1;
  final unit = math.pow(10, max.toString().length - 1).toInt();
  for (final step in const <int>[1, 2, 5]) {
    if (max <= unit * step) return unit * step;
  }
  return unit * 10;
}
