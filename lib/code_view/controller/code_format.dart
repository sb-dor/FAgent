import 'dart:math' as math;

import 'package:flutter_code_agent/_core/dart_analysis/analyzed_files.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:flutter_code_agent/code_view/data/dart_analysis_repository.dart';
import 'package:re_editor/re_editor.dart';

final RegExp _carriageReturn = RegExp(r'\r\n?');

/// [text] with `\n` for every `\r\n` and lone `\r`: the editor's lines have no line break, so what is
/// put into them, and every offset in it, must not count another one.
String withLineFeeds(String text) => text.replaceAll(_carriageReturn, '\n');

/// Which of two positions comes first in the text, as `compareTo` tells it.
int comparePositions(LspPosition a, LspPosition b) =>
    a.line != b.line ? a.line.compareTo(b.line) : a.character.compareTo(b.character);

/// The [edits] from the top of the text down, by the range that [rangeOf] gives. Those that begin at
/// one place are inserts, in the order they are listed, and then at most one replacement (LSP).
List<T> inTextOrder<T>(List<T> edits, LspRange Function(T edit) rangeOf) {
  final ordered = edits.indexed.toList()
    ..sort((a, b) {
      final (first, second) = (rangeOf(a.$2), rangeOf(b.$2));
      final byStart = comparePositions(first.start, second.start);
      if (byStart != 0) return byStart;
      final byEnd = comparePositions(first.end, second.end);
      return byEnd != 0 ? byEnd : a.$1.compareTo(b.$1);
    });
  return <T>[for (final (_, edit) in ordered) edit];
}

/// {@template text_lines}
/// Where the lines of a text are, to find places as LSP counts them in it.
/// {@endtemplate}
final class TextLines {
  /// {@macro text_lines}
  ///
  /// Every kind of line break ends a line, or only [lineBreak].
  TextLines(this._text, {Pattern? lineBreak}) {
    for (final match in (lineBreak ?? _anyLineBreak).allMatches(_text)) {
      _ends.add(match.start);
      _starts.add(match.end);
    }
    _ends.add(_text.length);
  }

  static final RegExp _anyLineBreak = RegExp(r'\r\n|\r|\n');

  final String _text;
  final List<int> _starts = <int>[0];

  /// Where each line ends, before its break.
  final List<int> _ends = <int>[];

  /// The offset of [position]; the end of its line, or of the text, for one past it (LSP).
  int offsetOf(LspPosition position) {
    final LspPosition(:line, :character) = position;
    if (line >= _starts.length) return _text.length;
    return _starts[line] + character.clamp(0, _ends[line] - _starts[line]);
  }

  /// The text in [range]; `null` when it is not all there.
  String? textIn(LspRange range) {
    final LspRange(:start, :end) = range;
    if (!_has(start) || !_has(end) || comparePositions(start, end) > 0) return null;
    return _text.substring(offsetOf(start), offsetOf(end));
  }

  /// The line of [position] up to it.
  String before(LspPosition position) =>
      _text.substring(offsetOf(LspPosition(line: position.line, character: 0)), offsetOf(position));

  bool _has(LspPosition position) =>
      position.line >= 0 &&
      position.line < _starts.length &&
      position.character >= 0 &&
      position.character <= _ends[position.line] - _starts[position.line];
}

/// Applies the analysis's [edits] (in document coordinates, none overlapping) to [editing] as one
/// undo step, every fold opened first. The caret stays on the same code: an edit before it shifts
/// it, one around it keeps it as far into the new text as it was into the old. The file's line
/// break stays as it was. With [undoStep] `false` they belong to the undo step of the edit just
/// made.
void applyTextEdits(
  CodeLineEditingController editing,
  List<LspTextEdit> edits, {
  bool undoStep = true,
}) {
  if (edits.isEmpty) return;
  unfoldAllChunks(editing);
  final lines = <String>[
    for (var i = 0; i < editing.codeLines.length; i++) editing.codeLines[i].text,
  ];
  final text = lines.join('\n');
  final offsetOf = TextLines(text, lineBreak: '\n').offsetOf;

  final selection = editing.selection;
  final caret = offsetOf(
    LspPosition(line: selection.extentIndex, character: selection.extentOffset),
  );
  final ranges = <(int, int, String)>[
    // From the bottom up.
    for (final edit in inTextOrder(edits, (edit) => edit.range).reversed)
      (offsetOf(edit.range.start), offsetOf(edit.range.end), withLineFeeds(edit.newText)),
  ];

  var result = text;
  var newCaret = caret;
  for (final (start, end, replacement) in ranges) {
    result = result.replaceRange(start, end, replacement);
    // An edit below the caret moves nothing before it.
    if (end <= caret) {
      newCaret += replacement.length - (end - start);
    } else if (start < caret) {
      // Edits below the caret came first and moved nothing: it is still at [caret].
      newCaret = start + math.min(caret - start, replacement.length);
    }
  }
  if (result == text) return;

  final before = result.substring(0, newCaret.clamp(0, result.length)).split('\n');
  final value = CodeLineEditingValue(
    codeLines: CodeLines.fromText(result),
    selection: CodeLineSelection.collapsed(index: before.length - 1, offset: before.last.length),
  );
  undoStep ? editing.runRevocableOp(() => editing.value = value) : editing.value = value;
}

/// Formats the Dart text [document] with the [analysis]: `false`, with nothing changed, for a
/// document that is not Dart text or is read-only, when the analysis has no edits (no server, a
/// syntax error, already formatted), and when the text changed or a change of several files began
/// while it was asked: that one is worth more than the format.
Future<bool> formatDocument(CodeDocument document, IDartAnalysisRepository analysis) async {
  if (document.kind != CodeDocumentKind.text || document.readOnly || !isDartFile(document.path)) {
    return false;
  }
  final editing = document.editing;
  final lines = editing.codeLines;
  final edits = await analysis.format(document.path, editing.text);
  if (edits == null || edits.isEmpty || !identical(lines, editing.codeLines)) return false;
  if (document.held) return false;
  document.changeAsApp(edits, () => applyTextEdits(editing, edits));
  return !identical(lines, editing.codeLines);
}
