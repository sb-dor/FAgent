import 'dart:math' as math;

final RegExp _backticks = RegExp('`+');

/// [code] as a Markdown block in [language]. The fence is longer than any in the code, which would
/// end the block.
String fencedCode(String code, {String language = ''}) {
  final longest = _backticks
      .allMatches(code)
      .fold(2, (most, run) => math.max(most, run[0]!.length));
  final fence = '`' * (longest + 1);
  return '$fence$language\n$code\n$fence';
}
