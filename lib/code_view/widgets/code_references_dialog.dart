import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/code_view/controller/code_navigation_controller.dart';
import 'package:flutter_code_agent/code_view/controller/code_workspace.dart';
import 'package:material_ui/material_ui.dart';

/// The [references] whose label or code contains [query], case-insensitively.
List<CodeReference> codeReferenceMatches(List<CodeReference> references, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return references;
  return <CodeReference>[
    for (final reference in references)
      if (reference.label.toLowerCase().contains(needle) ||
          reference.text.toLowerCase().contains(needle))
        reference,
  ];
}

/// Shows [references] under [title] like ⌘P: typing filters, ↑↓ and Enter pick one, "Open all" or
/// ⌘Enter takes every row shown, Esc closes. With [grouped] (the uses of a class) the created rows,
/// which come first, and the others have headings.
///
/// Returns the picked row alone, or all rows shown.
Future<List<CodeReference>?> showCodeReferences(
  BuildContext context, {
  required String title,
  required List<CodeReference> references,
  bool grouped = false,
}) => showDialog<List<CodeReference>>(
  context: context,
  builder: (context) =>
      CodeReferencesDialog(title: title, references: references, grouped: grouped),
);

/// {@template code_references_dialog}
/// The list [showCodeReferences] shows.
/// {@endtemplate}
class CodeReferencesDialog extends StatefulWidget {
  /// {@macro code_references_dialog}
  const CodeReferencesDialog({
    required this.title,
    required this.references,
    this.grouped = false,
    super.key,
  });

  /// "References to name (n)".
  final String title;

  /// The rows, in order.
  final List<CodeReference> references;

  /// Whether the created rows and the others have headings.
  final bool grouped;

  @override
  State<CodeReferencesDialog> createState() => _CodeReferencesDialogState();
}

class _CodeReferencesDialogState extends State<CodeReferencesDialog> {
  final TextEditingController _query = TextEditingController();
  final ScrollController _scroll = ScrollController();
  late List<CodeReference> _matches;

  /// What the list shows: the rows of [_matches] by index, each group after its heading.
  late List<({int row, bool heading})> _items;

  /// Files among [_matches].
  late int _files;
  int _highlighted = 0;

  /// Height of a row: the file line and the code line.
  static const double _rowExtent = 44;

  /// Height of a group's heading.
  static const double _headingExtent = 28;

  static double _extentOf(({int row, bool heading}) item) =>
      item.heading ? _headingExtent : _rowExtent;

  void _filter() {
    _matches = codeReferenceMatches(widget.references, _query.text);
    _files = firstOfEachFile(_matches).length;
    _items = <({int row, bool heading})>[
      for (var row = 0; row < _matches.length; row++) ...<({int row, bool heading})>[
        if (widget.grouped && (row == 0 || _matches[row].created != _matches[row - 1].created))
          (row: row, heading: true),
        (row: row, heading: false),
      ],
    ];
    _highlighted = 0;
  }

  /// Scrolls the list so the highlighted row is fully visible, with the heading right above it.
  void _reveal() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    var top = 0.0;
    var bottom = 0.0;
    for (final item in _items) {
      if (item.row > _highlighted) break;
      if (item.row < _highlighted) top += _extentOf(item);
      bottom += _extentOf(item);
    }
    if (top < position.pixels) {
      _scroll.jumpTo(top);
    } else if (bottom > position.pixels + position.viewportDimension) {
      _scroll.jumpTo((bottom - position.viewportDimension).clamp(0, position.maxScrollExtent));
    }
  }

  @override
  void initState() {
    super.initState();
    _filter();
    _query.addListener(() => setState(_filter));
  }

  void _pick([int? index]) {
    final at = index ?? _highlighted;
    if (at < _matches.length) Navigator.of(context).pop(<CodeReference>[_matches[at]]);
  }

  void _openAll() {
    if (_matches.isNotEmpty) Navigator.of(context).pop(_matches);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (step == 0 || _matches.isEmpty) return KeyEventResult.ignored;
    setState(() => _highlighted = (_highlighted + step).clamp(0, _matches.length - 1));
    _reveal();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final localization = Localization.of(context);
    return Dialog(
      alignment: const Alignment(0, -0.6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.large)),
      // Around everything: the focus can be on a row or the button too.
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.enter, meta: true, includeRepeats: false):
              _openAll,
          const SingleActivator(LogicalKeyboardKey.numpadEnter, meta: true, includeRepeats: false):
              _openAll,
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 0),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(color: colors.text),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: '⌘Enter',
                      child: TextButton(
                        onPressed: _matches.isEmpty ? null : _openAll,
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        child: Text(
                          _files > CodeWorkspace.openAllLimit
                              ? localization.codeOpenFirst(CodeWorkspace.openAllLimit)
                              : localization.codeOpenAll,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Focus(
                  onKeyEvent: _onKey,
                  child: TextField(
                    controller: _query,
                    autofocus: true,
                    onSubmitted: (_) => _pick(),
                    decoration: InputDecoration(
                      hintText: localization.codeReferencesFilter,
                      prefixIcon: const Icon(Icons.search, size: 18),
                      isDense: true,
                    ),
                  ),
                ),
              ),
              Flexible(
                child: ListView.builder(
                  controller: _scroll,
                  itemExtentBuilder: (index, _) =>
                      index < _items.length ? _extentOf(_items[index]) : null,
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 8),
                  itemCount: _items.length,
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    final reference = _matches[item.row];
                    return item.heading
                        ? _Heading(
                            text: reference.created
                                ? localization.codeReferencesCreated
                                : localization.codeReferencesOther,
                          )
                        : _ReferenceRow(
                            reference: reference,
                            highlighted: item.row == _highlighted,
                            onTap: () => _pick(item.row),
                          );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The heading of a group of rows.
class _Heading extends StatelessWidget {
  const _Heading({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
    child: Align(
      alignment: Alignment.bottomLeft,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: context.colors.muted, fontWeight: FontWeight.w600),
      ),
    ),
  );
}

/// One use: its file and line, and the code with the name in bold.
class _ReferenceRow extends StatelessWidget {
  const _ReferenceRow({required this.reference, required this.highlighted, required this.onTap});

  final CodeReference reference;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = reference.text;
    final start = reference.start.clamp(0, text.length);
    final end = reference.end.clamp(start, text.length);
    return InkWell(
      onTap: onTap,
      child: ColoredBox(
        color: highlighted ? colors.accentSoft : colors.bg.withValues(alpha: 0),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${reference.label}:${reference.line + 1}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.muted),
              ),
              Text.rich(
                TextSpan(
                  style: AppText.mono(context).copyWith(color: colors.text),
                  children: <InlineSpan>[
                    TextSpan(text: text.substring(0, start)),
                    TextSpan(
                      text: text.substring(start, end),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: text.substring(end)),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
