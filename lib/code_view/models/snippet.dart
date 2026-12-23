import 'package:flutter_code_agent/code_view/models/snippet_syntax.dart';
import 'package:flutter_code_agent/code_view/models/snippet_transform.dart';
import 'package:meta/meta.dart';

/// {@template snippet_range}
/// One place of a stop in the text of a [Snippet].
///
/// Every range is an object of its own: two with the same offsets are still two places.
/// {@endtemplate}
@immutable
final class SnippetRange {
  /// {@macro snippet_range}
  const SnippetRange({
    required this.stop,
    required this.start,
    required this.end,
    this.parent,
    this.transform,
  });

  /// The [SnippetStop.index] of its stop.
  final int stop;

  /// Where it begins in the snippet's text.
  final int start;

  /// Where it ends.
  final int end;

  /// The range it was written in: `${1:Foo}` in `${2:${1:Foo}State}`.
  final SnippetRange? parent;

  /// What it does to the text of its stop; `null` where the stop is typed.
  final SnippetTransform? transform;

  /// Whether it was written in [other], at any depth.
  bool isInside(SnippetRange other) {
    for (var outer = parent; outer != null; outer = outer.parent) {
      if (identical(outer, other)) return true;
    }
    return false;
  }

  @override
  String toString() => 'SnippetRange($stop, $start, $end)';
}

/// {@template snippet_stop}
/// A tab stop of a [Snippet]: where it sits in the text, once per mirror (`${1:name}` used twice).
/// {@endtemplate}
@immutable
final class SnippetStop {
  /// {@macro snippet_stop}
  const SnippetStop({required this.index, required this.offsets, this.choices = const <String>[]});

  /// `1`, `2`, … in Tab order; `0` is where the caret ends.
  final int index;

  /// `(start, end)` in the snippet's text, in order; every one shows the same text, or what its
  /// transform makes of it.
  final List<(int, int)> offsets;

  /// The options of `${1|a,b|}`; empty for a stop without a choice.
  final List<String> choices;

  @override
  String toString() => 'SnippetStop($index, $offsets)';
}

/// {@template snippet}
/// A snippet body in the VS Code language (stops, mirrors, choices, variables and transforms) as
/// the text it inserts and its tab stops, `1…n` then `0`.
/// {@endtemplate}
@immutable
final class Snippet {
  /// {@macro snippet}
  const Snippet._({
    required this.text,
    required this.stops,
    required this.ranges,
    this.indent = '',
  });

  /// Parses a snippet [body]: `$1`, `${1:name}`, `${1|a,b|}`, `$0`, `$NAME`, and transforms.
  ///
  /// A variable that is not in [variables] gives its default or nothing. A stop shows the same text
  /// everywhere: that of its first place that has some. A snippet without `$0` ends at its end.
  factory Snippet.parse(String body, {Map<String, String> variables = const <String, String>{}}) =>
      _SnippetRenderer(parseSnippetBody(body), variables).render();

  /// What is inserted.
  final String text;

  /// The tab stops, `1…n` then `0` (always there).
  final List<SnippetStop> stops;

  /// Every place of every stop in the order they were written: an outer one before those inside it.
  final List<SnippetRange> ranges;

  /// What [indented] put after every newline.
  final String indent;

  /// The snippet with [indent] after every newline (the indent of the line it goes into), its stops
  /// moved along.
  Snippet indented(String indent) {
    if (indent.isEmpty || !text.contains('\n')) return this;
    int shift(int offset) =>
        offset + indent.length * '\n'.allMatches(text.substring(0, offset)).length;
    final moved = <SnippetRange, SnippetRange>{};
    for (final range in ranges) {
      moved[range] = SnippetRange(
        stop: range.stop,
        start: shift(range.start),
        end: shift(range.end),
        parent: moved[range.parent],
        transform: range.transform,
      );
    }
    return Snippet._(
      text: text.replaceAll('\n', '\n$indent'),
      stops: <SnippetStop>[
        for (final stop in stops)
          SnippetStop(
            index: stop.index,
            offsets: <(int, int)>[
              for (final (start, end) in stop.offsets) (shift(start), shift(end)),
            ],
            choices: stop.choices,
          ),
      ],
      ranges: moved.values.toList(),
      indent: indent,
    );
  }

  @override
  String toString() => 'Snippet(${text.length} chars, $stops)';
}

/// Turns the pieces of a body into its text and the places of its stops.
final class _SnippetRenderer {
  _SnippetRenderer(this._nodes, this._variables) {
    _collect(_nodes);
  }

  final List<SnippetNode> _nodes;
  final Map<String, String> _variables;

  /// The places of every stop, as written.
  final Map<int, List<SnippetPlaceholder>> _placeholders = <int, List<SnippetPlaceholder>>{};

  void _collect(List<SnippetNode> nodes) {
    for (final node in nodes) {
      switch (node) {
        case SnippetText():
          break;
        case SnippetPlaceholder(:final index, :final children):
          (_placeholders[index] ??= <SnippetPlaceholder>[]).add(node);
          _collect(children);
        case SnippetVariable(:final children):
          _collect(children);
      }
    }
  }

  Snippet render() {
    final out = _render(_nodes, const <int>{});
    final text = out.text.toString();
    if (!out.ranges.any((range) => range.stop == 0)) {
      out.ranges.add(_OpenRange(0, text.length));
    }
    final closed = <_OpenRange, SnippetRange>{};
    final offsets = <int, List<(int, int)>>{};
    for (final range in out.ranges) {
      closed[range] = SnippetRange(
        stop: range.stop,
        start: range.start,
        end: range.end,
        parent: closed[range.parent],
        transform: range.transform,
      );
      (offsets[range.stop] ??= <(int, int)>[]).add((range.start, range.end));
    }
    final order = offsets.keys.where((index) => index != 0).toList()..sort();
    return Snippet._(
      text: text,
      stops: <SnippetStop>[
        for (final index in <int>[...order, 0])
          SnippetStop(index: index, offsets: offsets[index]!, choices: _choices(index)),
      ],
      ranges: closed.values.toList(),
    );
  }

  List<String> _choices(int index) {
    for (final placeholder in _placeholders[index] ?? const <SnippetPlaceholder>[]) {
      if (placeholder.choices.isNotEmpty) return placeholder.choices;
    }
    return const <String>[];
  }

  /// The text of [nodes] and the ranges in it. A stop of [within], the stops they stand in, is left
  /// out: nothing can hold itself.
  _Rendered _render(List<SnippetNode> nodes, Set<int> within) {
    final out = _Rendered();
    for (final node in nodes) {
      switch (node) {
        case SnippetText(:final value):
          out.text.write(value);
        case SnippetPlaceholder(:final index, :final transform):
          if (within.contains(index)) continue;
          final range = _OpenRange(index, out.text.length, transform: transform);
          out.ranges.add(range);
          final content = _content(node, <int>{...within, index});
          if (transform == null) {
            out.add(content, parent: range);
          } else {
            out.text.write(transform.apply(content.text.toString()));
          }
          range.end = out.text.length;
        case SnippetVariable(:final name, :final children, :final transform):
          final value = _variables[name];
          if (transform != null) {
            out.text.write(transform.apply(value ?? ''));
          } else if (value != null) {
            out.text.write(value);
          } else {
            out.add(_render(children, within));
          }
      }
    }
    return out;
  }

  /// What [placeholder] shows: the content of the first place of its stop that has text, its own
  /// when none has. Each is rendered once, or the cost would double with every stop inside a stop.
  _Rendered _content(SnippetPlaceholder placeholder, Set<int> within) {
    var own = _Rendered();
    for (final place in _placeholders[placeholder.index]!) {
      final content = _render(place.children, within);
      if (content.text.isNotEmpty) return content;
      if (identical(place, placeholder)) own = content;
    }
    return own;
  }
}

/// The text written so far and the ranges in it.
final class _Rendered {
  final StringBuffer text = StringBuffer();
  final List<_OpenRange> ranges = <_OpenRange>[];

  /// Writes [other], which stands in [parent], at the end. It is not to be used after that: its
  /// ranges are here now.
  void add(_Rendered other, {_OpenRange? parent}) {
    final offset = text.length;
    text.write(other.text);
    for (final range in other.ranges) {
      range
        ..start += offset
        ..end += offset
        ..parent ??= parent;
      ranges.add(range);
    }
  }
}

/// A [SnippetRange] while the text around it is not written yet.
final class _OpenRange {
  _OpenRange(this.stop, this.start, {this.transform}) : end = start;

  final int stop;
  final SnippetTransform? transform;
  int start;
  int end;
  _OpenRange? parent;
}
