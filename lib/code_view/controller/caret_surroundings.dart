import 'package:re_editor/re_editor.dart';

/// The document line of the caret; the first line the selection is on, and the text on its lines
/// before and after it.
typedef CaretSurroundings = ({
  int caretLine,
  String line,
  String before,
  String after,
  bool selected,
});

/// What is around the caret, and whether a change of the text was typed there: the completion list
/// and the parameter hints open for typing only.
extension CaretSurroundingsOf on CodeLineEditingController {
  /// The document line of the caret: a folded block above counts its hidden lines.
  int get caretLine {
    final index = selection.extentIndex;
    final line = codeLines.index2lineIndex(index);
    return line < 0 ? index : line;
  }

  /// The caret's line up to the caret.
  String get beforeCaret {
    final line = codeLines[selection.extentIndex].text;
    return line.substring(0, selection.extentOffset.clamp(0, line.length));
  }

  /// What is around the caret or the selection now.
  CaretSurroundings get surroundings {
    final line = codeLines[selection.startIndex].text;
    final last = codeLines[selection.endIndex].text;
    // A selection put back into a changed text can be past the end of its line.
    return (
      caretLine: caretLine,
      line: line,
      before: line.substring(0, selection.startOffset.clamp(0, line.length)),
      after: last.substring(selection.endOffset.clamp(0, last.length)),
      selected: !selection.isCollapsed,
    );
  }

  /// Whether the text changed since it was [lines], with the caret in [around], as typing changes
  /// it: right at the caret or the selection, with nothing else on its line touched. A fold or
  /// edits of the app (formatting, a reload) leave that line as it was, or change it elsewhere.
  bool isTypedSince(CodeLines lines, CaretSurroundings around) {
    if (identical(codeLines, lines) || !selection.isCollapsed) return false;
    final before = beforeCaret;
    final line = codeLines[selection.extentIndex].text;
    // A bracket typed with its pair adds to the text after the caret.
    if (line == around.line || !line.substring(before.length).endsWith(around.after)) return false;
    if (before == around.before) return around.selected;
    return before.startsWith(around.before) || around.before.startsWith(before);
  }
}
