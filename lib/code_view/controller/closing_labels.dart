import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/dart_closing_label.dart';
import 'package:re_editor/re_editor.dart';

/// By document line, joined: `// Column, Center`.
Map<int, String> labelTexts(List<DartClosingLabel> labels) {
  final texts = <int, String>{};
  for (final (:label, :line) in labels) {
    texts.update(line, (text) => '$text, $label', ifAbsent: () => '// $label');
  }
  return texts;
}

/// [labels] after the text went from [before] to [after]: those above the changed lines stay, those
/// below move along, and among the changed lines they go with the closing brackets.
///
/// Where it is not clear which bracket that is, the label goes: until the server sends new ones,
/// none is better than one on a wrong line. For the same text, and for typing in one line that
/// keeps its bracket, this is [labels] itself.
Map<int, String> movedLabels(Map<int, String> labels, List<String> before, List<String> after) {
  final shorter = math.min(before.length, after.length);
  var top = 0;
  while (top < shorter && _isSame(before[top], after[top])) {
    top++;
  }
  if (top == before.length && top == after.length) return labels;
  var bottom = 0;
  while (bottom < shorter - top &&
      _isSame(before[before.length - 1 - bottom], after[after.length - 1 - bottom])) {
    bottom++;
  }
  final beforeEnd = before.length - bottom;
  final afterEnd = after.length - bottom;
  // Typing in one line.
  if (beforeEnd - top == 1 &&
      afterEnd - top == 1 &&
      (!labels.containsKey(top) || _staysClosing(before[top], after[top]))) {
    return labels;
  }

  final changed = labels.keys.any((line) => line >= top && line < beforeEnd)
      ? _linesAfter(before, after, top: top, beforeEnd: beforeEnd, afterEnd: afterEnd)
      : const <int>[];
  final moved = <int, String>{};
  for (final MapEntry(key: line, value: text) in labels.entries) {
    if (line < top) {
      moved[line] = text;
    } else if (line >= beforeEnd) {
      moved[line + after.length - before.length] = text;
    } else if (changed[line - top] case final place when place >= 0) {
      moved[place] = text;
    }
  }
  return moved;
}

/// How many lines were added and removed at one place at most, for the code after it to be found
/// again.
const int _searchedLines = 40;

/// Where the lines of [before] from [top] to [beforeEnd] are in [after], which has other lines from
/// [top] to [afterEnd]; -1 for one that is gone or that no label can be on. One change of the app
/// can be in several places (an import above and a name at the caret, formatting), with untouched
/// lines between them.
List<int> _linesAfter(
  List<String> before,
  List<String> after, {
  required int top,
  required int beforeEnd,
  required int afterEnd,
}) {
  final places = List<int>.filled(beforeEnd - top, -1);
  // Lines moved up or down: all their brackets are still there.
  if (beforeEnd - top <= _searchedLines &&
      afterEnd - top <= _searchedLines &&
      _pairBrackets(before, after, top, beforeEnd, top, afterEnd, places, top, onlyAll: true)) {
    return places;
  }
  var from = top;
  var to = top;
  while (from < beforeEnd && to < afterEnd) {
    if (_isSameCode(before[from], after[to])) {
      places[from++ - top] = to++;
      continue;
    }
    final (:removed, :added) =
        _nextSame(before, after, from, to, beforeEnd, afterEnd) ??
        (removed: beforeEnd - from, added: afterEnd - to);
    if (removed > 0 && added > 0) {
      _pairBrackets(before, after, from, from + removed, to, to + added, places, top);
    }
    from += removed;
    to += added;
  }
  return places;
}

/// Finds the lines with a closing bracket among those of [before] from [from] to [fromEnd] in the
/// lines of [after] from [to] to [toEnd], and notes them in [places], which begins at the line
/// [top].
///
/// The first closes the innermost code, whatever else is on its line, so the server's labels keep
/// their order when lines change places. When there are as many as before, each is the same one, if
/// its line is: the same code, edited at the same place, or split or joined with the next one.
/// Otherwise only a line there is once in both is the same.
///
/// With [onlyAll] nothing is noted, and this is `false`, unless they all are the same code, in
/// whatever order.
bool _pairBrackets(
  List<String> before,
  List<String> after,
  int from,
  int fromEnd,
  int to,
  int toEnd,
  List<int> places,
  int top, {
  bool onlyAll = false,
}) {
  // A label may be on a line that does not look like it closes something: `':(')`.
  if (!onlyAll && fromEnd - from == 1 && toEnd - to == 1) {
    if (_staysClosing(before[from], after[to])) places[from - top] = to;
    return true;
  }
  final now = <int>[
    for (var line = to; line < toEnd; line++)
      if (_closes(after[line])) line,
  ];
  // No bracket is left: all of them are gone.
  if (now.isEmpty) return !onlyAll;
  final old = <int>[
    for (var line = from; line < fromEnd; line++)
      if (_closes(before[line])) line,
  ];
  final oldCount = _counted(before, old);
  final nowCount = _counted(after, now);
  if (mapEquals(oldCount, nowCount)) {
    for (var i = 0; i < old.length; i++) {
      places[old[i] - top] = now[i];
    }
    return true;
  }
  if (onlyAll) return false;
  if (old.length == now.length) {
    final edited = fromEnd - from == toEnd - to;
    for (var i = 0; i < old.length; i++) {
      final was = before[old[i]].trim();
      final line = after[now[i]].trim();
      if (edited && old[i] - from == now[i] - to || was.contains(line) || line.contains(was)) {
        places[old[i] - top] = now[i];
      }
    }
    return true;
  }
  var next = 0;
  for (final line in old) {
    final code = before[line].trim();
    if (oldCount[code] != 1 || nowCount[code] != 1) continue;
    final place = now.indexWhere((place) => after[place].trim() == code, next);
    if (place < 0) continue;
    places[line - top] = now[place];
    next = place + 1;
  }
  return true;
}

/// How often each code is in the [places] of [lines].
Map<String, int> _counted(List<String> lines, List<int> places) {
  final counted = <String, int>{};
  for (final place in places) {
    counted.update(lines[place].trim(), (count) => count + 1, ifAbsent: () => 1);
  }
  return counted;
}

/// Whether [line] closes a bracket of a line above it.
bool _closes(String line) {
  if (!_hasClosingBracket(line)) return false;
  var open = 0;
  for (var i = 0; i < line.length; i++) {
    switch (line.codeUnitAt(i)) {
      case 0x28 || 0x5B: // ( [
        open++;
      case 0x29 || 0x5D: // ) ]
        if (--open < 0) return true;
    }
  }
  return false;
}

/// Whether the edited line [now] still closes what [was] closed.
bool _staysClosing(String was, String now) =>
    _closes(now) || !_closes(was) && _hasClosingBracket(now);

bool _hasClosingBracket(String line) => line.contains(')') || line.contains(']');

/// The nearest place after [from] and [to] where the code is the same again, for two lines or up to
/// the end: a bracket alone is on many lines. `null` when there is none near.
({int removed, int added})? _nextSame(
  List<String> before,
  List<String> after,
  int from,
  int to,
  int beforeEnd,
  int afterEnd,
) {
  for (var distance = 1; distance <= _searchedLines; distance++) {
    for (var removed = 0; removed <= distance; removed++) {
      final old = from + removed;
      final now = to + distance - removed;
      if (old >= beforeEnd || now >= afterEnd || !_isSameCode(before[old], after[now])) continue;
      final oldEnds = old + 1 == beforeEnd;
      final nowEnds = now + 1 == afterEnd;
      if (oldEnds || nowEnds ? oldEnds && nowEnds : _isSameCode(before[old + 1], after[now + 1])) {
        return (removed: removed, added: distance - removed);
      }
    }
  }
  return null;
}

/// By identity first: an edit keeps the lines it does not touch.
bool _isSame(String a, String b) => identical(a, b) || a == b;

/// The same but for the indentation.
bool _isSameCode(String a, String b) {
  if (_isSame(a, b)) return true;
  final aIndent = _indentOf(a);
  final bIndent = _indentOf(b);
  return a.length - aIndent == b.length - bIndent && a.startsWith(b.substring(bIndent), aIndent);
}

int _indentOf(String line) {
  var indent = 0;
  while (indent < line.length && line.codeUnitAt(indent) == 0x20) {
    indent++;
  }
  return indent;
}

/// {@template closing_labels}
/// The closing labels of one text by document line. They are always moved from the text the server
/// sent them for to the text of now: so an undo has them all again, for which the server sends
/// nothing. While they are not [shown] there are none, and nothing is moved.
/// {@endtemplate}
final class ClosingLabels extends ValueNotifier<Map<int, String>> {
  /// {@macro closing_labels}
  ClosingLabels() : super(const <int, String>{});

  /// The last ones of the server, the text they are for, and its lines once they were needed.
  Map<int, String> _labels = const <int, String>{};
  CodeLines? _labelled;
  List<String>? _labelledLines;

  /// The text of now, and its lines once they were needed: the next labels mostly come for it.
  CodeLines? _text;
  List<String>? _lines;

  /// Whether they are shown.
  bool get shown => _shown;
  bool _shown = true;

  /// Takes the [labels] of the server, which are for [text].
  void take(List<DartClosingLabel> labels, CodeLines text) {
    final texts = labelTexts(labels);
    // The server sends them after every edit, mostly the same: nothing is painted for those.
    _labels = mapEquals(texts, value) ? value : texts;
    _become(text);
    _labelled = text;
    _labelledLines = _lines;
    if (_shown) value = _labels;
  }

  /// The text is [text] now.
  void follow(CodeLines text) {
    if (!_shown || identical(text, _text)) return;
    _become(text);
    value = _moved();
  }

  /// Shows or hides them; [text] is the text of this moment.
  void show(CodeLines text, {required bool shown}) {
    if (shown == _shown) return;
    _shown = shown;
    if (shown) _become(text);
    value = shown ? _moved() : const <int, String>{};
  }

  void _become(CodeLines text) {
    if (identical(text, _text)) return;
    _text = text;
    _lines = identical(text, _labelled) ? _labelledLines : null;
  }

  /// The labels of the server in the text of now.
  Map<int, String> _moved() {
    final labelled = _labelled;
    final text = _text;
    if (_labels.isEmpty || labelled == null || text == null || identical(text, labelled)) {
      return _labels;
    }
    return movedLabels(
      _labels,
      _labelledLines ??= _documentLines(labelled),
      _lines ??= _documentLines(text),
    );
  }

  /// The lines of [text], those of folded blocks included.
  static List<String> _documentLines(CodeLines text) {
    final lines = List<String>.filled(text.lineCount, '');
    var next = 0;
    void add(List<CodeLine> codeLines) {
      for (final codeLine in codeLines) {
        lines[next++] = codeLine.text;
        if (codeLine.chunks.isNotEmpty) add(codeLine.chunks);
      }
    }

    for (final segment in text.segments) {
      add(segment.codeLines);
    }
    return lines;
  }
}
