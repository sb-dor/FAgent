import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/completion_merge.dart';
import 'package:flutter_code_agent/code_view/controller/snippet_session.dart';
import 'package:flutter_code_agent/code_view/models/snippet.dart';
import 'package:re_editor/re_editor.dart';

/// Inserts [completion] at [caret]: it replaces its range (or the word before the caret) with its
/// text or snippet, indented like the line, and applies its additional edits (an `import`), all as
/// one undo step. The caret goes after the text, to the first stop of a snippet, or to its `$0`,
/// whose text is selected. [variables] are what a snippet can name (`TM_FILENAME`).
///
/// Returns the snippet to fill in now: the inserted one when it has tab stops, else [within], the
/// one the caret was in, when it can go on; `null` without any.
///
/// The text of an entry [fromServer] mostly has the indentation of the line already (`for`, `if`, an
/// override), and gets it only when it does not (`stful`, `main`).
///
/// Columns are UTF-16 code units, as LSP and Dart strings count them.
SnippetSession? applyCompletion(
  CodeLineEditingController editing,
  DartCompletion completion, {
  required LspPosition caret,
  Map<String, String> variables = const <String, String>{},
  SnippetSession? within,
  bool fromServer = false,
}) {
  final range = completion.edit?.range ?? _wordBefore(editing.codeLines[caret.line].text, caret);
  final body = withLineFeeds(completion.insertText);
  var indent = RegExp(r'^[ \t]*').stringMatch(editing.codeLines[range.start.line].text) ?? '';
  if (fromServer && _isIndented(body, indent)) indent = '';
  final snippet = completion.isSnippet
      ? Snippet.parse(body, variables: variables).indented(indent)
      : null;
  final text = snippet?.text ?? body.replaceAll('\n', '\n$indent');

  // First the edits elsewhere: a snippet around the caret only moves with them.
  final additional = completion.additionalEdits;
  var start = positionAfter(range.start, additional);
  if (additional.isEmpty) {
    editing.replaceSelection(
      text,
      CodeLineSelection(
        baseIndex: range.start.line,
        baseOffset: range.start.character,
        extentIndex: range.end.line,
        extentOffset: range.end.character,
      ),
    );
  } else {
    applyTextEdits(editing, additional);
    within?.onEditsOutside(additional);
    final end = LspPosition(
      line: start.line + range.end.line - range.start.line,
      character: range.end.line == range.start.line
          ? start.character + range.end.character - range.start.character
          : range.end.character,
    );
    applyTextEdits(editing, <LspTextEdit>[
      LspTextEdit(
        range: LspRange(start: start, end: end),
        newText: text,
      ),
    ], undoStep: false);
    editing.makeCursorCenterIfInvisible();
  }

  if (within != null) {
    // Now, while the caret is after the text: the mirrors get all of it, also when the inserted
    // snippet is the one to go on with. One before the text moves it.
    within.onEdit();
    start = _startOfTextAtCaret(editing, text);
  }

  if (snippet == null) {
    _selectIn(editing, text, (text.length, text.length), start);
  } else if (startSnippet(editing, snippet, start) case final session?) {
    return session;
  }
  // The caret moved on.
  within?.onEdit();
  return (within?.active ?? false) ? within : null;
}

/// Goes to the first place of [snippet], whose text was just put at [start]: returns the session of
/// one with tab stops; the text of a lone `$0` is only selected.
SnippetSession? startSnippet(
  CodeLineEditingController editing,
  Snippet snippet,
  LspPosition start,
) {
  if (snippet.stops.length > 1) {
    return SnippetSession(editing, line: start.line, column: start.character, snippet: snippet);
  }
  _selectIn(editing, snippet.text, snippet.stops.single.offsets.first, start);
  return null;
}

/// Selects the [offsets] of [text], which is at [start] in the document.
void _selectIn(
  CodeLineEditingController editing,
  String text,
  (int, int) offsets,
  LspPosition start,
) {
  final (from, to) = offsets;
  final base = _positionIn(text, from, start);
  final extent = _positionIn(text, to, start);
  editing.selection = CodeLineSelection(
    baseIndex: base.line,
    baseOffset: base.character,
    extentIndex: extent.line,
    extentOffset: extent.character,
  );
}

/// Whether every line of [text] after the first one begins with [indent]; empty ones do not count.
bool _isIndented(String text, String indent) =>
    text.split('\n').skip(1).every((line) => line.trim().isEmpty || line.startsWith(indent));

/// Where [text], which ends at the caret of [editing], starts.
LspPosition _startOfTextAtCaret(CodeLineEditingController editing, String text) {
  final CodeLineSelection(extentIndex: line, extentOffset: character) = editing.selection;
  final lines = text.split('\n');
  if (lines.length == 1) return LspPosition(line: line, character: character - text.length);
  final first = line - lines.length + 1;
  return LspPosition(
    line: first,
    character: editing.codeLines[first].text.length - lines.first.length,
  );
}

/// Where the [offset] in [text] is in the document that has [text] at [start].
LspPosition _positionIn(String text, int offset, LspPosition start) {
  final lines = text.substring(0, offset).split('\n');
  return LspPosition(
    line: start.line + lines.length - 1,
    character: lines.length == 1 ? start.character + lines.single.length : lines.last.length,
  );
}

/// The identifier before [caret] on [line].
LspRange _wordBefore(String line, LspPosition caret) {
  final before = line.substring(0, caret.character.clamp(0, line.length));
  return LspRange(
    start: LspPosition(
      line: caret.line,
      character: before.length - identifierBefore(before).length,
    ),
    end: caret,
  );
}

/// Where [position] is after the [edits] that come before it, all in the coordinates of the text
/// before them.
LspPosition positionAfter(LspPosition position, List<LspTextEdit> edits) {
  // The end of the last edit, as it was and as it is now: what follows it on its line moves along.
  var old = const LspPosition(line: 0, character: 0);
  var moved = old;
  LspPosition after(LspPosition place) => place.line == old.line
      ? LspPosition(line: moved.line, character: moved.character + place.character - old.character)
      : LspPosition(line: moved.line + place.line - old.line, character: place.character);
  for (final LspTextEdit(:range, :newText) in inTextOrder(edits, (edit) => edit.range)) {
    if (comparePositions(range.end, position) > 0) continue;
    final text = withLineFeeds(newText);
    moved = _positionIn(text, text.length, after(range.start));
    old = range.end;
  }
  return after(position);
}
