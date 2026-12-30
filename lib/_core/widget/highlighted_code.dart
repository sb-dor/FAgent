import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/highlight/code_theme.dart';
import 'package:flutter_code_agent/_core/highlight/code_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// {@template highlighted_code}
/// Read-only code in the syntax colors of the theme. The code is highlighted once, not at every
/// rebuild.
/// {@endtemplate}
class HighlightedCode extends StatefulWidget {
  /// {@macro highlighted_code}
  const HighlightedCode({
    required this.code,
    required this.language,
    required this.style,
    this.selectable = false,
    super.key,
  });

  /// The code.
  final String code;

  /// Its language, a name `codeLanguageOf` or `codeLanguageNamed` returns.
  final String language;

  /// The font, and the color of what has none of its own.
  final TextStyle style;

  /// Whether the code can be selected by itself; leave it off inside a `SelectionArea`.
  final bool selectable;

  @override
  State<HighlightedCode> createState() => _HighlightedCodeState();
}

class _HighlightedCodeState extends State<HighlightedCode> {
  late List<List<CodeToken>> _lines = highlightCode(widget.code, widget.language);

  @override
  void didUpdateWidget(HighlightedCode oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code != widget.code || oldWidget.language != widget.language) {
      _lines = highlightCode(widget.code, widget.language);
    }
  }

  @override
  Widget build(BuildContext context) {
    final styles = codeThemeStyles(context.colors, language: widget.language);
    final span = TextSpan(
      style: widget.style,
      children: <InlineSpan>[
        for (final (index, line) in _lines.indexed) ...<InlineSpan>[
          if (index > 0) const TextSpan(text: '\n'),
          ...codeSpans(line, styles),
        ],
      ],
    );
    return widget.selectable ? SelectableText.rich(span) : Text.rich(span);
  }
}
