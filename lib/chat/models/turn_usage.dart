import 'package:meta/meta.dart';

/// {@template turn_usage}
/// The tokens of one turn, or of several added together, as the agent counted them.
///
/// Read from the `usage` of the `session/prompt` result (unstable ACP), which the Claude, Codex and
/// Gemini adapters fill for the turn alone. [input] does not include the cache: the cache is in
/// [cachedRead] and [cachedWrite].
/// {@endtemplate}
@immutable
final class TurnUsage {
  /// {@macro turn_usage}
  const TurnUsage({
    required this.input,
    required this.output,
    required this.total,
    this.cachedRead = 0,
    this.cachedWrite = 0,
    this.thought = 0,
  });

  /// The usage in [json] (the result's `usage` object); `null` when it is not an object of counts
  /// or counts no tokens (Gemini answers a slash command with zeros).
  static TurnUsage? fromJson(Object? json) {
    if (json is! Map<Object?, Object?>) return null;
    int? count(String key) => switch (json[key]) {
      final num value when value >= 0 => value.toInt(),
      _ => null,
    };
    final input = count('inputTokens');
    final output = count('outputTokens');
    if (input == null || output == null) return null;
    final cachedRead = count('cachedReadTokens') ?? 0;
    final cachedWrite = count('cachedWriteTokens') ?? 0;
    final total = count('totalTokens') ?? input + output + cachedRead + cachedWrite;
    if (total == 0) return null;
    return TurnUsage(
      input: input,
      output: output,
      total: total,
      cachedRead: cachedRead,
      cachedWrite: cachedWrite,
      thought: count('thoughtTokens') ?? 0,
    );
  }

  /// Input tokens, without the cache.
  final int input;

  /// Output tokens.
  final int output;

  /// All tokens, as the agent summed them.
  final int total;

  /// Input tokens read from the cache.
  final int cachedRead;

  /// Input tokens written to the cache.
  final int cachedWrite;

  /// Reasoning tokens.
  final int thought;

  /// Both usages added together.
  TurnUsage operator +(TurnUsage other) => TurnUsage(
    input: input + other.input,
    output: output + other.output,
    total: total + other.total,
    cachedRead: cachedRead + other.cachedRead,
    cachedWrite: cachedWrite + other.cachedWrite,
    thought: thought + other.thought,
  );

  @override
  bool operator ==(Object other) =>
      other is TurnUsage &&
      other.input == input &&
      other.output == output &&
      other.total == total &&
      other.cachedRead == cachedRead &&
      other.cachedWrite == cachedWrite &&
      other.thought == thought;

  @override
  int get hashCode => Object.hash(input, output, total, cachedRead, cachedWrite, thought);

  @override
  String toString() =>
      'TurnUsage(input: $input, output: $output, total: $total, cachedRead: $cachedRead, '
      'cachedWrite: $cachedWrite, thought: $thought)';
}
