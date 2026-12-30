import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/markdown_style.dart';
import 'package:flutter_code_agent/_core/highlight/code_language.dart';
import 'package:flutter_code_agent/_core/widget/highlighted_code.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

/// {@template app_markdown}
/// Markdown in the colors of the app, with the code of fenced blocks highlighted by the language
/// they name.
/// {@endtemplate}
class AppMarkdown extends StatelessWidget {
  /// {@macro app_markdown}
  const AppMarkdown({required this.data, this.selectable = false, this.styleSheet, super.key});

  /// The Markdown text.
  final String data;

  /// Whether the text can be selected by itself; leave it off inside a `SelectionArea`.
  final bool selectable;

  /// The style, [appMarkdownStyle] by default.
  final MarkdownStyleSheet? styleSheet;

  @override
  Widget build(BuildContext context) {
    final style = styleSheet ?? appMarkdownStyle(context);
    return MarkdownBody(
      data: data,
      selectable: selectable,
      styleSheet: style,
      builders: <String, MarkdownElementBuilder>{
        'pre': _CodeBlockBuilder(selectable: selectable, padding: style.codeblockPadding),
      },
    );
  }
}

/// Builds the fenced and indented blocks; the box around them stays the one of the style sheet.
class _CodeBlockBuilder extends MarkdownElementBuilder {
  _CodeBlockBuilder({required this.selectable, required this.padding});

  final bool selectable;
  final EdgeInsetsGeometry? padding;

  /// Of the block being visited.
  String _language = 'plaintext';

  @override
  bool isBlockElement() => true;

  @override
  void visitElementBefore(md.Element element) {
    // `<pre><code class="language-dart">`
    final code = element.children?.whereType<md.Element>().firstOrNull;
    const prefix = 'language-';
    final name = code?.attributes['class'];
    _language = codeLanguageNamed(
      name != null && name.startsWith(prefix) ? name.substring(prefix.length) : null,
    );
  }

  @override
  Widget visitText(md.Text text, TextStyle? preferredStyle) => _CodeBlock(
    code: text.text.endsWith('\n') ? text.text.substring(0, text.text.length - 1) : text.text,
    language: _language,
    selectable: selectable,
    padding: padding,
  );
}

/// The code of a block, scrolled sideways instead of wrapped.
class _CodeBlock extends StatefulWidget {
  const _CodeBlock({
    required this.code,
    required this.language,
    required this.selectable,
    required this.padding,
  });

  final String code;
  final String language;
  final bool selectable;
  final EdgeInsetsGeometry? padding;

  @override
  State<_CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<_CodeBlock> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: _scroll,
    child: SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: widget.padding,
      child: HighlightedCode(
        code: widget.code,
        language: widget.language,
        selectable: widget.selectable,
        style: AppText.mono(context),
      ),
    ),
  );
}
