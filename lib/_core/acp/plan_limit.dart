import 'package:meta/meta.dart';

/// {@template plan_limit}
/// One limit of the user's plan (five hours, a week), as the agent reported it.
/// {@endtemplate}
@immutable
final class PlanLimit {
  /// {@macro plan_limit}
  const PlanLimit({required this.window, required this.endsAt, this.used, this.isReached = false});

  /// The agent's name of it: `five_hour`, `seven_day`, `seven_day_opus` and the like.
  final String window;

  /// When it starts again.
  final DateTime endsAt;

  /// How much of it is used, from 0 to 1.
  final double? used;

  /// Nothing more goes until [endsAt].
  final bool isReached;

  @override
  bool operator ==(Object other) =>
      other is PlanLimit &&
      other.window == window &&
      other.endsAt == endsAt &&
      other.used == used &&
      other.isReached == isReached;

  @override
  int get hashCode => Object.hash(window, endsAt, used, isReached);

  @override
  String toString() => 'PlanLimit($window: ${used ?? '?'} until $endsAt, reached: $isReached)';
}

/// The limits in a `usage_update` of Claude Code; empty for any other update.
List<PlanLimit> planLimitsOf(Map<String, Object?>? update) {
  final info = switch (update?['_meta']) {
    {'_claude/rateLimit': final Map<Object?, Object?> info} => info,
    _ => null,
  };
  if (info == null) return const <PlanLimit>[];
  final limits = <PlanLimit>[
    if (info['unifiedWindows'] case final Map<Object?, Object?> windows)
      for (final MapEntry(:key, :value) in windows.entries)
        if (value is Map<Object?, Object?>) ?_limitOf('$key', value),
  ];
  // Older versions report only the window that counts now; it can also be one of a model.
  if (info['rateLimitType'] case final String window
      when !limits.any((limit) => limit.window == window)) {
    if (_limitOf(window, info) case final limit?) limits.add(limit);
  }
  return limits;
}

PlanLimit? _limitOf(String window, Map<Object?, Object?> json) => switch (json['resetsAt']) {
  final num seconds => PlanLimit(
    window: window,
    endsAt: DateTime.fromMillisecondsSinceEpoch(seconds.toInt() * 1000),
    used: switch (json['utilization']) {
      final num used => used.toDouble(),
      _ => null,
    },
    isReached: json['status'] == 'rejected',
  ),
  _ => null,
};

/// When the limit ends that made a turn fail with [message] and [data]; `null` when it failed for
/// another reason or nobody said.
///
/// What the agent [reported] of its limits wins over the time in the text, which is rounded.
DateTime? planLimitEnd(
  String message,
  Object? data, {
  required List<PlanLimit> reported,
  required DateTime now,
}) {
  final fields = data is Map<Object?, Object?> ? data : const <Object?, Object?>{};
  final isLimit =
      fields['errorKind'] == 'rate_limit' || fields['codexErrorInfo'] == 'usageLimitExceeded';
  if (!isLimit) return null;
  final ends = <DateTime>[
    for (final limit in reported)
      if (limit.isReached && limit.endsAt.isAfter(now)) limit.endsAt,
  ]..sort();
  return ends.lastOrNull ?? _timeIn('$message\n${fields['message'] ?? ''}', now);
}

const List<String> _months = <String>[
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'oct',
  'nov',
  'dec',
];

/// "resets 5am", "resets Jan 3, 5:30pm", "try again at Jan 2nd, 2027 9:41 AM".
final RegExp _time = RegExp(
  r'(?:resets|try again at)\s+(?:([a-z]{3})[a-z]*\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(\d{4}))?,?\s+(?:at\s+)?)?'
  r'(\d{1,2})(?::(\d{2}))?\s*([ap])m\b',
  caseSensitive: false,
);

DateTime? _timeIn(String text, DateTime now) {
  final match = _time.firstMatch(text);
  if (match == null) return null;
  final hour = int.parse(match[4]!);
  final minute = int.parse(match[5] ?? '0');
  if (hour < 1 || hour > 12 || minute > 59) return null;
  final hour24 = hour % 12 + (match[6]!.toLowerCase() == 'p' ? 12 : 0);
  final name = match[1];
  if (name == null) {
    final today = DateTime(now.year, now.month, now.day, hour24, minute);
    return today.isAfter(now) ? today : DateTime(now.year, now.month, now.day + 1, hour24, minute);
  }
  final month = _months.indexOf(name.toLowerCase()) + 1;
  if (month == 0) return null;
  final day = int.parse(match[2]!);
  if (match[3] case final year?) return DateTime(int.parse(year), month, day, hour24, minute);
  final thisYear = DateTime(now.year, month, day, hour24, minute);
  return thisYear.isAfter(now) ? thisYear : DateTime(now.year + 1, month, day, hour24, minute);
}
