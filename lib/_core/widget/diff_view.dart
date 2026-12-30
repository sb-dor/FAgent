import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/highlight/code_language.dart';
import 'package:flutter_code_agent/_core/highlight/code_theme.dart';
import 'package:flutter_code_agent/_core/highlight/code_tokens.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/utils/line_diff.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// {@template diff_view}
/// A file change as a unified line diff in the syntax colors of the file's language, used by tool
/// cards and permission cards.
/// {@endtemplate}
class DiffView extends StatelessWidget {
  /// {@macro diff_view}
  const DiffView({
    required this.path,
    required this.newText,
    this.oldText,
    this.maxLines = 400,
    this.lines,
    super.key,
  });

  /// File path (shown relative to its folder name).
  final String path;

  /// Text before; `null` for a new file.
  final String? oldText;

  /// Text after.
  final String newText;

  /// Lines rendered before the rest is summarized.
  final int maxLines;

  /// The diff of [oldText] and [newText], computed by the caller; `null`
  /// while it is still being computed (a placeholder is shown).
  final List<DiffLine>? lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    final lines = this.lines;
    final stats = lines == null ? null : LineDiff.stats(lines);
    final mono = theme.textTheme.bodySmall?.copyWith(fontFamily: 'Menlo', height: 1.35);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(AppRadius.medium),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${p.basename(p.dirname(path))}/${p.basename(path)}',
                    style: mono?.copyWith(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (stats == null)
                  const SizedBox.shrink()
                else if (oldText == null)
                  Text(Localization.of(context).newFile, style: theme.textTheme.labelSmall)
                else ...<Widget>[
                  Text(
                    '+${stats.added}',
                    style: theme.textTheme.labelSmall?.copyWith(color: colors.ok),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '−${stats.removed}',
                    style: theme.textTheme.labelSmall?.copyWith(color: colors.danger),
                  ),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: colors.border),
          if (lines == null)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                Localization.of(context).diffComputing,
                style: mono?.copyWith(color: colors.muted),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectionArea(
                child: _DiffLines(path: path, lines: lines, maxLines: maxLines, style: mono),
              ),
            ),
        ],
      ),
    );
  }
}

/// The first [maxLines] of [lines], highlighted once for each new diff.
class _DiffLines extends StatefulWidget {
  const _DiffLines({
    required this.path,
    required this.lines,
    required this.maxLines,
    required this.style,
  });

  final String path;
  final List<DiffLine> lines;
  final int maxLines;
  final TextStyle? style;

  @override
  State<_DiffLines> createState() => _DiffLinesState();
}

class _DiffLinesState extends State<_DiffLines> {
  late List<List<CodeToken>> _tokens = _highlight();

  @override
  void didUpdateWidget(_DiffLines oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The callers keep the list of a diff they have computed, so this is a new diff.
    if (!identical(oldWidget.lines, widget.lines) ||
        oldWidget.path != widget.path ||
        oldWidget.maxLines != widget.maxLines) {
      _tokens = _highlight();
    }
  }

  /// The pieces of every shown line. The old and the new text are highlighted apart: a comment or
  /// a string that only one of them opens must not color the other.
  List<List<CodeToken>> _highlight() {
    final shown = widget.lines.take(widget.maxLines).toList();
    final language = codeLanguageOf(widget.path);
    List<List<CodeToken>> side(DiffLineKind other) => highlightCode(
      <String>[
        for (final line in shown)
          if (line.kind != other) line.text,
      ].join('\n'),
      language,
    );
    final before = side(DiffLineKind.added);
    final after = side(DiffLineKind.removed);
    final tokens = <List<CodeToken>>[];
    var old = 0;
    var current = 0;
    for (final line in shown) {
      // A kept line looks as it does in the new text.
      tokens.add(line.kind == DiffLineKind.removed ? before[old] : after[current]);
      if (line.kind != DiffLineKind.added) old++;
      if (line.kind != DiffLineKind.removed) current++;
    }
    return tokens;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = widget.style;
    final styles = codeThemeStyles(colors, language: codeLanguageOf(widget.path));
    final hidden = widget.lines.length - _tokens.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final (index, tokens) in _tokens.indexed)
          ColoredBox(
            color: switch (widget.lines[index].kind) {
              DiffLineKind.added => colors.okSoft,
              DiffLineKind.removed => colors.dangerSoft,
              DiffLineKind.same => Colors.transparent,
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(text: widget.lines[index].mark),
                    TextSpan(
                      style: TextStyle(color: colors.text),
                      children: codeSpans(tokens, styles),
                    ),
                  ],
                ),
                style: style,
                softWrap: false,
              ),
            ),
          ),
        if (hidden > 0)
          Padding(
            padding: const EdgeInsets.all(10),
            child: Text('… $hidden', style: style),
          ),
      ],
    );
  }
}
