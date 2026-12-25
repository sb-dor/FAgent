import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';

final RegExp _identifierCharacter = RegExp(r'[A-Za-z0-9_$]');

/// How many entries of the server stay above the snippets: half of the rows the list shows at once.
const int _leading = 4;

/// Whether [character] can be in a Dart identifier.
bool isIdentifierCharacter(String character) => _identifierCharacter.hasMatch(character);

/// The rows of the completion list for the caret after [before], the text of the document line
/// [line] up to it.
///
/// The entries of the [server], in its order, are narrowed by the word before the caret, made of
/// [wordCharacter] (those of a Dart identifier when `null`): those that start with it, then those
/// that contain it. The [snippets] for the word before the caret, and after them the server's own,
/// follow the first [_leading] entries and those named exactly like the word: two letters begin
/// dozens of classes, and below them nobody would see a snippet. One named exactly like the word is
/// first, unless a declaration has that name. All of them are first when their word begins before
/// the identifier (`doc-im`, `@m`): no entry of the server starts with it. A snippet of the server
/// whose name the user took is left out.
///
/// No Flutter here: the merge is measured on its own.
List<DartCompletion> mergeCompletions({
  required String before,
  required int line,
  required List<DartCompletion> server,
  required SnippetIndex? snippets,
  RegExp? wordCharacter,
}) {
  final found = snippets == null ? null : _snippetsFor(before, snippets);
  final typed = found == null ? '' : before.substring(found.start);
  final identifier = wordBefore(before, wordCharacter ?? _identifierCharacter);
  final word = identifier.toLowerCase();
  final byStart = <DartCompletion>[];
  final byPart = <DartCompletion>[];
  var declared = false;
  for (final item in server) {
    final name = item.filterText;
    if (item.kind == DartCompletionKind.snippet) {
      if (snippets != null && snippets.isUserName(name)) continue;
    } else if (item.kind != DartCompletionKind.keyword && name == typed) {
      declared = true;
    }
    final lowerCase = name.toLowerCase();
    if (lowerCase.startsWith(word)) {
      byStart.add(item);
    } else if (lowerCase.contains(word)) {
      byPart.add(item);
    }
  }
  final sorted = word.length < SnippetIndex.minWordLength
      ? (leading: byStart, snippets: const <DartCompletion>[], rest: const <DartCompletion>[])
      : _aroundSnippets(byStart, identifier);
  if (found == null) {
    return <DartCompletion>[...sorted.leading, ...sorted.snippets, ...sorted.rest, ...byPart];
  }

  final range = LspRange(
    start: LspPosition(line: line, character: found.start),
    end: LspPosition(line: line, character: before.length),
  );
  final first = <DartCompletion>[];
  final others = <DartCompletion>[];
  for (final match in found.matches) {
    (match.prefix == typed && !declared ? first : others).add(_rowOf(match, range));
  }
  final longer = typed.length > word.length;
  return <DartCompletion>[
    ...first,
    if (longer) ...others,
    ...sorted.leading,
    if (!longer) ...others,
    ...sorted.snippets,
    ...sorted.rest,
    ...byPart,
  ];
}

/// The entries that start with [word], in their order: those above the snippets, the server's own
/// snippets below them, and the rest.
({List<DartCompletion> leading, List<DartCompletion> snippets, List<DartCompletion> rest})
_aroundSnippets(List<DartCompletion> items, String word) {
  final leading = <DartCompletion>[];
  final snippets = <DartCompletion>[];
  final rest = <DartCompletion>[];
  for (final item in items) {
    final isSnippet = item.kind == DartCompletionKind.snippet;
    if (leading.length < _leading || (!isSnippet && item.filterText == word)) {
      leading.add(item);
    } else {
      (isSnippet ? snippets : rest).add(item);
    }
  }
  return (leading: leading, snippets: snippets, rest: rest);
}

/// The snippets for the word at the end of [before]; `null` after a `.`, in a string and in a
/// comment.
({int start, List<SnippetMatch> matches})? _snippetsFor(String before, SnippetIndex snippets) {
  final found = snippets.matchesBefore(before);
  if (found == null) return null;
  if (found.start > 0 && before[found.start - 1] == '.') return null;
  return insideStringOrComment(before) ? null : found;
}

DartCompletion _rowOf(SnippetMatch match, LspRange range) => DartCompletion(
  label: match.prefix,
  kind: DartCompletionKind.snippet,
  detail: match.template.description,
  insertText: match.template.body,
  isSnippet: true,
  edit: LspTextEdit(range: range, newText: match.template.body),
);

/// The identifier at the end of [before].
String identifierBefore(String before) => wordBefore(before, _identifierCharacter);

/// The word at the end of [before] whose characters match [character].
String wordBefore(String before, RegExp character) {
  var start = before.length;
  while (start > 0 && character.hasMatch(before[start - 1])) {
    start--;
  }
  return before.substring(start);
}

/// Whether the end of [before], the beginning of a line, is in a string or a comment. The code of an
/// interpolation (`'${`) is in neither.
///
/// Only this line is looked at: one inside a string or comment that began above counts as code.
bool insideStringOrComment(String before) {
  // The open strings, and for the code in each of them its open braces: the text is in a string
  // while there is one more string than code.
  final strings = <({String quote, bool raw})>[];
  final braces = <int>[];
  var i = 0;
  while (i < before.length) {
    if (strings.length > braces.length) {
      final (:quote, :raw) = strings.last;
      if (before.startsWith(quote, i)) {
        strings.removeLast();
        i += quote.length;
      } else if (!raw && before.startsWith(r'${', i)) {
        braces.add(0);
        i += 2;
      } else {
        i += !raw && before[i] == r'\' ? 2 : 1;
      }
      continue;
    }
    if (before.startsWith('//', i)) return true;
    if (before.startsWith('/*', i)) {
      final end = _endOfComment(before, i);
      if (end == null) return true;
      i = end;
      continue;
    }
    final character = before[i];
    if (character == "'" || character == '"') {
      final triple = character * 3;
      final quote = before.startsWith(triple, i) ? triple : character;
      strings.add((quote: quote, raw: _isRaw(before, i)));
      i += quote.length;
      continue;
    }
    if (braces.isNotEmpty) {
      if (character == '{') {
        braces.last++;
      } else if (character == '}') {
        braces.last == 0 ? braces.removeLast() : braces.last--;
      }
    }
    i++;
  }
  return strings.length > braces.length;
}

/// Whether the quote at [index] of [text] follows the `r` of a raw string.
bool _isRaw(String text, int index) =>
    index > 0 && text[index - 1] == 'r' && (index == 1 || !isIdentifierCharacter(text[index - 2]));

/// Where the block comment that starts at [start] of [text] ends, those inside it included; `null`
/// when it does not.
int? _endOfComment(String text, int start) {
  var depth = 0;
  var i = start;
  while (i < text.length) {
    if (text.startsWith('/*', i)) {
      depth++;
      i += 2;
    } else if (text.startsWith('*/', i)) {
      depth--;
      i += 2;
      if (depth == 0) return i;
    } else {
      i++;
    }
  }
  return null;
}
