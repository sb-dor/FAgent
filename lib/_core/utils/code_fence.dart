import 'dart:math' as math;

final RegExp _backticks = RegExp('`+');

/// [code] as a Markdown block in [language]. The fence is longer than any in the code, which would
/// end the block.
String fencedCode(String code, {String language = ''}) {
  final fence = '`' * (math.max(_longestRun(code), 2) + 1);
  return '$fence$language\n$code\n$fence';
}

/// [code] as a piece of code in a line of Markdown, whatever is in it.
String inlineCode(String code) {
  final line = code.replaceAll(RegExp(r'\s+'), ' ');
  final ticks = '`' * (_longestRun(line) + 1);
  final space = line.startsWith('`') || line.endsWith('`') ? ' ' : '';
  return '$ticks$space$line$space$ticks';
}

/// How many backticks stand together in [code] at most.
int _longestRun(String code) =>
    _backticks.allMatches(code).fold(0, (most, run) => math.max(most, run[0]!.length));
