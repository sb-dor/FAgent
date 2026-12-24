import 'package:flutter_code_agent/_core/dart_analysis/models/dart_code_action.dart';
import 'package:flutter_code_agent/code_view/controller/code_format.dart';
import 'package:flutter_code_agent/code_view/controller/completion_edit.dart';
import 'package:flutter_code_agent/code_view/controller/snippet_session.dart';
import 'package:flutter_code_agent/code_view/models/snippet.dart';
import 'package:re_editor/re_editor.dart';

/// Applies [edits] as one undo step. Returns the snippet to fill in, null without places for Tab.
///
/// Of several snippets the first one in the text with such places is filled in, the others are only
/// written out. The server has indented their text for its place. Without a snippet the caret stays
/// on the same code.
SnippetSession? applyActionEdits(CodeLineEditingController editing, List<DartActionEdit> edits) {
  final ordered = inTextOrder(edits, (edit) => edit.edit.range);
  final written = writtenOut(ordered);
  applyTextEdits(editing, written);

  final snippets = <(int, Snippet)>[
    for (final (index, (:edit, :isSnippet)) in ordered.indexed)
      if (isSnippet) (index, _snippetOf(edit)),
  ];
  if (snippets.isEmpty) return null;
  final (index, snippet) = snippets.firstWhere(
    (entry) => entry.$2.stops.length > 1,
    orElse: () => snippets.first,
  );
  final start = positionAfter(written[index].range.start, written.sublist(0, index));
  final session = startSnippet(editing, snippet, start);
  editing.makeCursorCenterIfInvisible();
  return session;
}

/// The [edits] with the text their snippets put into the document.
List<LspTextEdit> writtenOut(List<DartActionEdit> edits) => <LspTextEdit>[
  for (final (:edit, :isSnippet) in edits)
    if (isSnippet) LspTextEdit(range: edit.range, newText: _snippetOf(edit).text) else edit,
];

Snippet _snippetOf(LspTextEdit edit) => Snippet.parse(withLineFeeds(edit.newText));
