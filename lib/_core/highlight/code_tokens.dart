import 'package:flutter/painting.dart';
import 'package:flutter_code_agent/_core/highlight/code_language.dart';
import 'package:flutter_code_agent/_core/highlight/code_theme.dart';
import 'package:meta/meta.dart';
import 'package:re_highlight/re_highlight.dart';

/// A piece of one line of code: its text and its highlight scope (`null` for plain text). The
/// scopes around it come first: `string-subst-variable`.
typedef CodeToken = ({String text, String? scope});

/// Longer code is shown plain: highlighting runs on the UI thread, about 1 ms per 1000 characters.
@visibleForTesting
const int maxHighlightedChars = 30000;

final Highlight _highlight = Highlight()..registerLanguages(codeModes);

/// The lines of [code] in pieces of one scope each; a line without any text has none. [language] is
/// a name of [codeModes], anything else is plain text.
List<List<CodeToken>> highlightCode(String code, String language) {
  if (language != 'plaintext' &&
      codeModes.containsKey(language) &&
      code.length <= maxHighlightedChars) {
    final lines = _LineRenderer();
    _highlight.highlight(code: code, language: language).render(lines);
    // The highlighter swallows its own errors and returns what it had by then.
    if (lines.length == code.length) return lines.lines;
  }
  return <List<CodeToken>>[
    for (final line in code.split('\n'))
      <CodeToken>[if (line.isNotEmpty) (text: line, scope: null)],
  ];
}

/// [tokens] as spans in [styles].
List<TextSpan> codeSpans(List<CodeToken> tokens, Map<String, TextStyle> styles) => <TextSpan>[
  for (final token in tokens) TextSpan(text: token.text, style: codeStyleOf(styles, token.scope)),
];

/// Cuts the highlighted tree into lines.
class _LineRenderer implements HighlightRenderer {
  final List<List<CodeToken>> lines = <List<CodeToken>>[<CodeToken>[]];
  final List<String?> _scopes = <String?>[];

  /// Characters rendered so far, line breaks included.
  int length = 0;

  @override
  void addText(String text) {
    length += text.length;
    final scope = _scopes.isEmpty ? null : _scopes.last;
    final parts = text.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) lines.add(<CodeToken>[]);
      if (parts[i].isNotEmpty) lines.last.add((text: parts[i], scope: scope));
    }
  }

  @override
  void openNode(DataNode node) {
    final outer = _scopes.isEmpty ? null : _scopes.last;
    final scope = node.scope;
    _scopes.add(outer == null || scope == null ? scope ?? outer : '$outer-$scope');
  }

  @override
  void closeNode(DataNode node) => _scopes.removeLast();
}
