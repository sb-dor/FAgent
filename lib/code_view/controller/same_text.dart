import 'package:re_editor/re_editor.dart';

/// Whether [a] and [b] are the same text, whatever is folded in either.
///
/// Fit for every key: an edit shares the lists of lines it does not touch with the text before it,
/// and those are not looked into. (`==` of [CodeLines] compares the folds too, and how the lines are
/// stored: in a long file a character typed and deleted leaves another value.)
bool isSameText(CodeLines a, CodeLines b) {
  if (identical(a, b)) return true;
  if (a.lineCount != b.lineCount) return false;
  final left = _LineWalk(a);
  final right = _LineWalk(b);
  while (left.moveToLine() && right.moveToLine()) {
    if (left.atStart && right.atStart && identical(left.lines, right.lines)) {
      left.skipList();
      right.skipList();
    } else if (left.take() != right.take()) {
      return false;
    }
  }
  // The line counts are equal, so both ended.
  return true;
}

/// Goes through the lines of a text in document order, into the folded blocks too.
final class _LineWalk {
  _LineWalk(CodeLines text) : _segments = text.segments;

  final List<CodeLineSegment> _segments;
  int _nextSegment = 0;

  /// The lists around [lines], each with the place to go on at.
  final List<(List<CodeLine>, int)> _outer = <(List<CodeLine>, int)>[];

  /// The list it is in: a segment, or the block folded under a line.
  List<CodeLine> lines = const <CodeLine>[];
  int _next = 0;

  /// Whether no line of [lines] was taken yet.
  bool get atStart => _next == 0;

  /// Leaves the lists that ended; `false` at the end of the text.
  bool moveToLine() {
    while (_next >= lines.length) {
      if (_outer.isNotEmpty) {
        final (list, next) = _outer.removeLast();
        lines = list;
        _next = next;
      } else if (_nextSegment < _segments.length) {
        lines = _segments[_nextSegment++].codeLines;
        _next = 0;
      } else {
        return false;
      }
    }
    return true;
  }

  /// The text of the line it is at; goes on to the next, the first folded under it if there is one.
  String take() {
    final line = lines[_next++];
    if (line.chunks.isNotEmpty) {
      _outer.add((lines, _next));
      lines = line.chunks;
      _next = 0;
    }
    return line.text;
  }

  /// Goes past [lines] with everything folded in them.
  void skipList() => _next = lines.length;
}
