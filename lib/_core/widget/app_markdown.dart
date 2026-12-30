import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/markdown_style.dart';
import 'package:flutter_code_agent/_core/highlight/code_language.dart';
import 'package:flutter_code_agent/_core/widget/copy_on_hover.dart';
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
  const AppMarkdown({
    required this.data,
    this.selectable = false,
    this.copyableCode = false,
    this.onOpenLink,
    this.isLinkInCode,
    this.styleSheet,
    super.key,
  });

  /// The Markdown text.
  final String data;

  /// Whether the text can be selected by itself; leave it off inside a `SelectionArea`.
  final bool selectable;

  /// Whether the blocks of code have a button that copies them.
  final bool copyableCode;

  /// Called with the address of a clicked link; `null` leaves links as text.
  final ValueChanged<String>? onOpenLink;

  /// Whether a piece of inline code is a link to what it says, a path for example.
  final bool Function(String code)? isLinkInCode;

  /// The style, [appMarkdownStyle] by default.
  final MarkdownStyleSheet? styleSheet;

  @override
  Widget build(BuildContext context) {
    final style = styleSheet ?? appMarkdownStyle(context);
    return MarkdownBody(
      data: data,
      selectable: selectable,
      styleSheet: style,
      onTapLink: onOpenLink == null
          ? null
          : (_, href, _) {
              if (href != null) onOpenLink!(href);
            },
      inlineSyntaxes: <md.InlineSyntax>[
        if (onOpenLink != null)
          if (isLinkInCode case final isLink?) _LinkInCode(isLink),
      ],
      builders: <String, MarkdownElementBuilder>{
        'pre': _CodeBlockBuilder(
          selectable: selectable,
          copyable: copyableCode,
          padding: style.codeblockPadding,
        ),
      },
    );
  }
}

/// Inline code that leads somewhere: a link in the font of code.
class _LinkInCode extends md.InlineSyntax {
  /// Not the text of a link, which has an address of its own.
  _LinkInCode(this._isLink) : super(r'(?<!`)`([^`\s]+)`(?!`|\]\()', startCharacter: 0x60);

  final bool Function(String code) _isLink;

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final code = match[1]!;
    final text = md.Text(code);
    parser.addNode(
      md.Element('code', <md.Node>[
        if (_isLink(code)) md.Element('a', <md.Node>[text])..attributes['href'] = code else text,
      ]),
    );
    return true;
  }
}

/// Builds the fenced and indented blocks; the box around them stays the one of the style sheet.
class _CodeBlockBuilder extends MarkdownElementBuilder {
  _CodeBlockBuilder({required this.selectable, required this.copyable, required this.padding});

  final bool selectable;
  final bool copyable;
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
  Widget visitText(md.Text text, TextStyle? preferredStyle) {
    final code = text.text.endsWith('\n')
        ? text.text.substring(0, text.text.length - 1)
        : text.text;
    final block = _CodeBlock(
      code: code,
      language: _language,
      selectable: selectable,
      padding: padding,
    );
    if (!copyable) return block;
    // As wide as the text around it, so the button does not stand on a short line.
    return CopyOnHover(
      text: code,
      child: SizedBox(width: double.infinity, child: block),
    );
  }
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
