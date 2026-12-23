import 'dart:math' as math;

import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/models/snippet.dart';
import 'package:re_editor/re_editor.dart';

/// {@template snippet_session}
/// A snippet just inserted into [CodeLineEditingController]: Tab and ⇧Tab move between its stops,
/// typing in a stop copies the text to its mirrors, and the session ends at `$0`, on [end], or when
/// the caret leaves the snippet.
///
/// A mirror with a transform keeps its text while the stop is typed and changes when Tab or ⇧Tab
/// leaves it. Typing over a stop drops the stops inside it.
///
/// Offsets are kept in the text joined with `\n` (what columns count), whatever the file's line
/// break.
/// {@endtemplate}
final class SnippetSession {
  /// {@macro snippet_session}
  ///
  /// [snippet] was inserted at [line] and [column]; the first stop is selected.
  SnippetSession(this._editing, {required int line, required int column, required this._snippet}) {
    _text = _current();
    final base = _offsetOf(_text, line, column);
    _span = (base, base + _snippet.text.length);
    _places = <SnippetRange, (int, int)>{
      for (final range in _snippet.ranges) range: (base + range.start, base + range.end),
    };
    _select(0);
  }

  final CodeLineEditingController _editing;
  final Snippet _snippet;

  /// Where the ranges of [_snippet] are now, in the order they were written. A range that was typed
  /// over is not here. Every change makes a new map: [_seen] keeps the old ones.
  late Map<SnippetRange, (int, int)> _places;

  /// The whole inserted snippet.
  late (int, int) _span;

  /// The text the offsets are about.
  late String _text;

  /// The lines of the editor the offsets are about.
  late CodeLines _lines;

  /// What was selected in [_text] before the edit that comes next: the edit replaces it.
  late (int, int) _selected;

  /// A selected letter the caret went to the end of without a change of the text. That is all there
  /// is to see when the same letter is typed over it: what is typed next replaces it too. A longer
  /// selection cannot be typed over so, there the caret was only moved (→).
  (int, int)? _retyped;

  /// The offsets of every text the session left in the editor: undo and redo bring back the same
  /// [CodeLines] object, and with it these.
  final Expando<_Offsets> _seen = Expando<_Offsets>();

  /// The position of the active stop in [Snippet.stops].
  int _active = 0;
  bool _ended = false;

  /// The session's own edits are not the user's.
  bool _writing = false;

  /// Whether Tab still moves between stops.
  bool get active => !_ended;

  /// The options of the active stop; empty when it is no choice.
  List<String> get choices => _ended ? const <String>[] : _snippet.stops[_active].choices;

  /// The text of the active stop, without the indent its lines got.
  String get activeText {
    final range = _ended ? null : _typedRange(_snippet.stops[_active].index);
    return range == null ? '' : _textOf(range);
  }

  /// Whether the caret is in the text of the active stop or at its end.
  bool get caretInStop {
    final range = _ended ? null : _typedRange(_snippet.stops[_active].index);
    if (range == null) return false;
    final (start, end) = _places[range]!;
    final caret = _caretIn(_text);
    return start <= caret && caret <= end;
  }

  String _current() => _editing.codeLines.asString(TextLineBreak.lf);

  /// The offset of the caret in [text], what the editor shows.
  int _caretIn(String text) =>
      _offsetOf(text, _editing.selection.extentIndex, _editing.selection.extentOffset);

  /// The offsets of the selection in [text], what the editor shows.
  (int, int) _selectionIn(String text) {
    final selection = _editing.selection;
    return (
      _offsetOf(text, selection.startIndex, selection.startOffset),
      _offsetOf(text, selection.endIndex, selection.endOffset),
    );
  }

  /// The ranges of the stop with [index] that are still there.
  Iterable<SnippetRange> _rangesOf(int index) => _places.keys.where((range) => range.stop == index);

  /// The range the stop with [index] is typed in: the first one without a transform.
  SnippetRange? _typedRange(int index) {
    final ranges = _rangesOf(index);
    return ranges.where((range) => range.transform == null).firstOrNull ?? ranges.firstOrNull;
  }

  String _textOf(SnippetRange range) {
    final (start, end) = _places[range]!;
    return _text.substring(start, end).replaceAll('\n${_snippet.indent}', '\n');
  }

  String _indented(String text) => text.replaceAll('\n', '\n${_snippet.indent}');

  /// Selects the stop at [position]; `$0` puts the caret there and ends the session.
  void _select(int position) {
    _active = position;
    final index = _snippet.stops[position].index;
    final range = _typedRange(index);
    // `$0` was typed over: the end of the snippet, as without one.
    _show(range == null ? (_span.$2, _span.$2) : _places[range]!, undoStep: true);
    if (index == 0) _ended = true;
  }

  /// Selects the next stop; `false` when the session is over.
  bool next() {
    if (_ended) return false;
    var position = _active + 1;
    while (position < _snippet.stops.length - 1 && !_remains(position)) {
      position++;
    }
    _updateTransforms();
    _select(position);
    return true;
  }

  /// Selects the previous stop; `false` at the first one or when the session is over.
  bool previous() {
    if (_ended) return false;
    var position = _active - 1;
    while (position >= 0 && !_remains(position)) {
      position--;
    }
    if (position < 0) return false;
    _updateTransforms();
    _select(position);
    return true;
  }

  /// Whether the stop at [position] has a range that was not typed over.
  bool _remains(int position) => _rangesOf(_snippet.stops[position].index).isNotEmpty;

  /// Puts [option] in place of the active stop's text, and into its mirrors; the caret goes after
  /// it and the stop stays active.
  void choose(String option) {
    if (_ended) return;
    final range = _typedRange(_snippet.stops[_active].index);
    if (range == null) return;
    final (start, end) = _places[range]!;
    _replace(range, start, end, _indented(option));
    final caret = _places[range]!.$2;
    _show((caret, caret), undoStep: true);
  }

  /// Ends the session.
  void end() => _ended = true;

  /// The editor changed: offsets follow the edit, an edit inside a stop is copied to its mirrors,
  /// and a caret outside the snippet ends the session.
  void onEdit() {
    if (_ended || _writing) return;
    if (identical(_editing.codeLines, _lines)) {
      _followSelection();
    } else if (!_adopt()) {
      _ended = true;
      return;
    }
    final caret = _caretIn(_text);
    if (caret < _span.$1 || caret > _span.$2) _ended = true;
  }

  /// The [edits], in the coordinates of the text before them, were applied elsewhere in the document
  /// (an `import`): the snippet moves with them. One inside the snippet ends the session.
  void onEditsOutside(List<LspTextEdit> edits) {
    final (start, end) = _span;
    if (edits.map(_offsetsOf).any((edit) => edit.$2 > start && edit.$1 < end)) _ended = true;
    onAppEdits(edits);
  }

  /// The app applied the [edits] (formatting), in the coordinates of the text before them: the stops
  /// move with them, and nothing is copied to the mirrors. One across the edge of a stop ends the
  /// session.
  void onAppEdits(List<LspTextEdit> edits) {
    if (_ended) return;
    final changes = edits.map(_offsetsOf).toList();
    final span = _moved(_span, changes);
    final places = <SnippetRange, (int, int)>{
      for (final MapEntry(key: range, value: place) in _places.entries)
        range: ?_moved(place, changes),
    };
    if (span == null || places.length < _places.length) {
      _ended = true;
      return;
    }
    _span = span;
    _places = places;
    _text = _current();
    _remember();
  }

  /// The [edit] as offsets in [_text].
  _Edit _offsetsOf(LspTextEdit edit) {
    final LspRange(:start, :end) = edit.range;
    return (
      _offsetOf(_text, start.line, start.character),
      _offsetOf(_text, end.line, end.character),
      withLineFeeds(edit.newText),
    );
  }

  /// Where [place] is after the [edits]; `null` when one runs across its edge. What is inserted
  /// right before or after it stays outside.
  static (int, int)? _moved((int, int) place, List<_Edit> edits) {
    final (start, end) = place;
    var (movedStart, movedEnd) = place;
    for (final (from, to, insert) in edits) {
      final delta = insert.length - (to - from);
      if (to <= start) {
        movedStart += delta;
      } else if (from < start) {
        return null;
      }
      if (from >= end) continue;
      if (to > end) return null;
      movedEnd += delta;
    }
    // An empty one goes after what is inserted there.
    return (movedStart, math.max(movedStart, movedEnd));
  }

  /// Takes over the text the editor has now; `false` when the session cannot go on in it.
  bool _adopt() {
    final now = _current();
    if (_seen[_editing.codeLines] case final offsets?) {
      // Undo or redo. Nothing is copied to the mirrors: the text is whole as it is, and an edit
      // here would throw the redo away.
      _places = offsets.places;
      _span = offsets.span;
      _active = offsets.active;
      _text = now;
    } else if (now != _text && _editing.canRedo) {
      // An undo to a text from before the snippet.
      return false;
    } else {
      final edit = _typedEdit(now) ?? _changeBetween(_text, now, caret: _caretIn(now));
      if (edit != null && !_follow(now, edit)) return false;
    }
    _remember();
    return true;
  }

  void _remember() {
    _lines = _editing.codeLines;
    _selected = _selectionIn(_text);
    _retyped = null;
    _seen[_lines] = (places: _places, span: _span, active: _active);
  }

  /// The selection changed and the text did not.
  void _followSelection() {
    final selected = _selectionIn(_text);
    if (selected == _selected) return;
    final (start, end) = _selected;
    _retyped = end - start == 1 && selected == (end, end) ? _selected : null;
    _selected = selected;
  }

  /// The edit that made [after] of the text, `(from, to, insert)`, when it put something in place of
  /// the selection: a letter, a pair of brackets, a paste. Only the selection tells where: a text
  /// can begin or end like the one it replaces, or like its neighbour. `null` for another edit
  /// (Backspace, a moved line, an input method), or none.
  _Edit? _typedEdit(String after) {
    if (!_editing.selection.isCollapsed) return null;
    final (from, to) = _selected;
    final insertEnd = after.length - (_text.length - to);
    final caret = _caretIn(after);
    if (caret < from || caret > insertEnd) return null;
    if (from == to && insertEnd == from) return null;
    if (!after.startsWith(_text.substring(0, from)) || !after.endsWith(_text.substring(to))) {
      return null;
    }
    final insert = after.substring(from, insertEnd);
    if (_retyped case (final start, final end)?) {
      return (start, end, _text.substring(start, end) + insert);
    }
    return (from, to, insert);
  }

  /// Follows the user's [edit] that made [after] of the text; `false` when it runs across a stop.
  bool _follow(String after, _Edit edit) {
    final caret = _caretIn(after);
    final (from, to, insert) = edit;
    if (from < _span.$1 && to > _span.$1) return false;
    final edited = _editedRange(from, to);
    if (edited == null) {
      if (_places.values.any((place) => place.$1 < to && place.$2 > from)) return false;
      _splice(null, from, to, insert);
      return true;
    }
    final caretInRange = caret - _places[edited]!.$1;
    _replace(edited, from, to, insert);
    if (edited.transform != null) {
      // Typed by hand, it is the user's text and no mirror any more.
      _places = <SnippetRange, (int, int)>{..._places}..remove(edited);
    }
    if (_text != after) {
      final place = _places[edited]!.$1 + caretInRange;
      _show((place, place), undoStep: false);
    }
    return true;
  }

  /// The range an edit of [from]–[to] belongs to, `null` when none holds it.
  SnippetRange? _editedRange(int from, int to) {
    final holders = <SnippetRange>[
      for (final MapEntry(key: range, value: (start, end)) in _places.entries)
        if (start <= from && to <= end) range,
    ];
    if (holders.isEmpty) return null;
    final activeIndex = _snippet.stops[_active].index;
    // Ranges can touch, or have the same text: the active stop is the one that is typed in.
    // Without it, the innermost.
    var edited =
        holders
            .where((range) => range.stop == activeIndex && range.transform == null)
            .firstOrNull ??
        holders.firstWhere((range) => !holders.any((other) => other.isInside(range)));
    // Well inside a stop of the active one it is that stop's edit.
    for (final range in holders) {
      final (start, end) = _places[range]!;
      final within = from == to ? start < from && to < end : start < from || to < end;
      if (within && range.isInside(edited)) edited = range;
    }
    // A transformed mirror inside a stop is dropped, and the edit is the stop's.
    if (edited.transform == null) return edited;
    for (var outer = edited.parent; outer != null; outer = outer.parent) {
      // The one right around it can be gone: deleted in part.
      if (outer.transform == null && _places.containsKey(outer)) return outer;
    }
    return edited;
  }

  /// Replaces [from]–[to] in [range] by [insert], and the same part of the stop's other ranges.
  void _replace(SnippetRange range, int from, int to, String insert) {
    final (start, end) = _places[range]!;
    final before = _text.substring(start, end);
    _splice(range, from, to, insert);
    if (range.transform != null) return;
    for (final mirror in _snippet.ranges) {
      if (mirror.stop != range.stop || mirror.transform != null || identical(mirror, range)) {
        continue;
      }
      final place = _places[mirror];
      if (place == null) continue;
      final (mirrorStart, mirrorEnd) = place;
      if (_text.substring(mirrorStart, mirrorEnd) == before) {
        _splice(mirror, mirrorStart + from - start, mirrorStart + to - start, insert);
      } else {
        final (start, end) = _places[range]!;
        _splice(mirror, mirrorStart, mirrorEnd, _text.substring(start, end));
      }
    }
  }

  /// Gives the mirrors with a transform the text their stops have now.
  void _updateTransforms() {
    final updated = <SnippetRange>{};
    for (final range in _snippet.ranges) {
      _updateTransform(range, updated);
    }
  }

  /// Updates [range] when it has a transform and is not in [updated] yet, after those inside the
  /// text it is made of.
  void _updateTransform(SnippetRange range, Set<SnippetRange> updated) {
    final transform = range.transform;
    if (transform == null || !_places.containsKey(range) || !updated.add(range)) return;
    final source = _typedRange(range.stop);
    if (source == null || source.transform != null) return;
    for (final inner in _snippet.ranges) {
      if (inner.isInside(source)) _updateTransform(inner, updated);
    }
    final (start, end) = _places[range]!;
    final value = _indented(transform.apply(_textOf(source)));
    if (value != _text.substring(start, end)) _splice(range, start, end, value);
  }

  /// Replaces [from]–[to] of the text by [insert] and moves the offsets. [edited], the range it
  /// happens in, grows or shrinks, and so do those around it; the ranges inside it that it touches
  /// are dropped.
  void _splice(SnippetRange? edited, int from, int to, String insert) {
    final delta = insert.length - (to - from);
    final typedOver = edited != null && from < to && _places[edited] == (from, to);
    final places = <SnippetRange, (int, int)>{};
    var writtenAfter = false;
    for (final MapEntry(key: range, value: (start, end)) in _places.entries) {
      if (identical(range, edited)) writtenAfter = true;
      if (edited != null && (identical(range, edited) || edited.isInside(range))) {
        places[range] = (start, end + delta);
      } else if (typedOver && range.isInside(edited)) {
        continue;
      } else if (start >= to && (end > from || writtenAfter)) {
        // An empty range right at an insertion goes after it only when it was written after it.
        places[range] = (start + delta, end + delta);
      } else if (end <= from) {
        places[range] = (start, end);
      }
    }
    _places = places;
    final (start, end) = _span;
    if (to <= start && from < start) {
      _span = (start + delta, end + delta);
    } else if (to <= end) {
      _span = (start, end + delta);
    } else if (from < end) {
      _span = (start, from + insert.length);
    }
    _text = _text.replaceRange(from, to, insert);
  }

  /// Shows [_text] in the editor with [selection]. A change is an undo step of its own, or with
  /// [undoStep] `false` a part of the user's edit just made: undo takes both back.
  void _show((int, int) selection, {required bool undoStep}) {
    _writing = true;
    try {
      final shown = _current();
      final selected = _selectionOf(selection);
      if (shown == _text) {
        _editing.selection = selected;
      } else {
        final value = CodeLineEditingValue(codeLines: _linesAfter(shown), selection: selected);
        if (undoStep) {
          _editing.runRevocableOp(() => _editing.value = value);
        } else {
          // A paste or a deletion can still have its mark for a new undo step set while its
          // listeners run; an empty operation clears it.
          _editing
            ..runRevocableOp(() {})
            ..value = value;
        }
      }
    } finally {
      _writing = false;
    }
    _remember();
  }

  /// The lines of [_text]; those that are as in [shown], the editor's text, stay the same objects.
  CodeLines _linesAfter(String shown) {
    final shortest = math.min(shown.length, _text.length);
    final prefix = _commonPrefix(shown, _text, shortest);
    final suffix = _commonSuffix(shown, _text, shortest - prefix);
    final (first, _) = _positionOf(shown, prefix);
    final (last, _) = _positionOf(shown, shown.length - suffix);
    final start = prefix == 0 ? 0 : _text.lastIndexOf('\n', prefix - 1) + 1;
    final end = _text.indexOf('\n', _text.length - suffix);
    final before = _editing.codeLines;
    final lines = before.sublines(0, first);
    for (final line in _text.substring(start, end < 0 ? null : end).split('\n')) {
      lines.add(CodeLine(line));
    }
    if (last + 1 < before.length) lines.addFrom(before, last + 1);
    return lines;
  }

  CodeLineSelection _selectionOf((int, int) range) {
    final (startLine, startColumn) = _positionOf(_text, range.$1);
    final (endLine, endColumn) = _positionOf(_text, range.$2);
    return CodeLineSelection(
      baseIndex: startLine,
      baseOffset: startColumn,
      extentIndex: endLine,
      extentOffset: endColumn,
    );
  }
}

/// What [SnippetSession] knows about one text.
typedef _Offsets = ({Map<SnippetRange, (int, int)> places, (int, int) span, int active});

/// A replacement in a text: from, to, and what is there instead.
typedef _Edit = (int, int, String);

int _offsetOf(String text, int line, int column) {
  var offset = 0;
  for (var i = 0; i < line; i++) {
    final next = text.indexOf('\n', offset);
    if (next < 0) return text.length;
    offset = next + 1;
  }
  final end = text.indexOf('\n', offset);
  return math.min(offset + column, end < 0 ? text.length : end);
}

(int, int) _positionOf(String text, int offset) {
  final before = text.substring(0, offset.clamp(0, text.length));
  final line = '\n'.allMatches(before).length;
  return (line, offset - (before.lastIndexOf('\n') + 1));
}

/// The smallest edit that makes [after] of [before]; `null` when they are the same.
///
/// An `o` typed after `foo` could be any of the three: the one before the [caret] is meant.
_Edit? _changeBetween(String before, String after, {required int caret}) {
  if (before == after) return null;
  final shortest = math.min(before.length, after.length);
  var prefix = _commonPrefix(before, after, shortest);
  var suffix = _commonSuffix(before, after, shortest - prefix);
  final afterCaret = _commonSuffix(before, after, math.min(shortest, after.length - caret));
  final beforeCaret = _commonPrefix(before, after, shortest - afterCaret);
  // An edit elsewhere than at the caret (an indent) would only look larger from there.
  if (beforeCaret + afterCaret >= prefix + suffix) (prefix, suffix) = (beforeCaret, afterCaret);
  return (prefix, before.length - suffix, after.substring(prefix, after.length - suffix));
}

int _commonPrefix(String a, String b, int most) {
  var length = 0;
  while (length < most && a.codeUnitAt(length) == b.codeUnitAt(length)) {
    length++;
  }
  return length;
}

int _commonSuffix(String a, String b, int most) {
  var length = 0;
  while (length < most &&
      a.codeUnitAt(a.length - 1 - length) == b.codeUnitAt(b.length - 1 - length)) {
    length++;
  }
  return length;
}
