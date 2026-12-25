import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:re_editor/re_editor.dart';

/// Where the code is in the editor's box: its left edge beside the line numbers, its right and
/// bottom edges or those of the scrollbars, where its lines begin (scrolled sideways left of
/// [left]), and what the open find panel covers.
typedef CodeLinesPlace = ({
  double left,
  double right,
  double bottom,
  double lineStart,
  Rect? findPanel,
});

/// {@template code_closing_labels}
/// Draws the closing [labels] over the editor, each after the end of its line and never over the
/// line numbers, a scrollbar or the find panel. The editor does not know of them, so
/// they are no part of the text and the code scrolls no further for them; the pointer goes through
/// to the editor.
///
/// It paints on its own from the lines the editor has laid out, and a text is laid out once and
/// kept.
/// {@endtemplate}
class CodeClosingLabels extends LeafRenderObjectWidget {
  /// {@macro code_closing_labels}
  const CodeClosingLabels({
    required this.labels,
    required this.editing,
    required this.lines,
    required this.placeOf,
    required this.moves,
    required this.textStyle,
    super.key,
  });

  /// The labels by document line.
  final ValueListenable<Map<int, String>> labels;

  /// The text; a folded block counts its hidden lines.
  final CodeLineEditingController editing;

  /// The lines in view and where they are: the notifier the editor gives its `indicatorBuilder`,
  /// once it has.
  final ValueListenable<CodeIndicatorValueNotifier?> lines;

  /// Where the code is now, asked for at every paint.
  final CodeLinesPlace Function() placeOf;

  /// What moves that: both scrollers and the find panel.
  final Listenable moves;

  /// Style of a label.
  final TextStyle textStyle;

  /// How many laid out texts are kept, unless more labels than that are in view.
  static const int keptTexts = 100;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCodeClosingLabels(
    labels: labels,
    editing: editing,
    lines: lines,
    placeOf: placeOf,
    moves: moves,
    textStyle: textStyle,
  );

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) {
    (renderObject as _RenderCodeClosingLabels)
      ..labels = labels
      ..editing = editing
      ..lines = lines
      ..placeOf = placeOf
      ..moves = moves
      ..textStyle = textStyle;
  }
}

final class _RenderCodeClosingLabels extends RenderBox with RelayoutWhenSystemFontsChangeMixin {
  _RenderCodeClosingLabels({
    required this._labels,
    required this._editing,
    required this._lines,
    required this.placeOf,
    required this._moves,
    required this._textStyle,
  });

  CodeLinesPlace Function() placeOf;

  /// The texts laid out in the current style, the one drawn longest ago first.
  final Map<String, TextPainter> _painters = <String, TextPainter>{};

  /// The notifier of [lines] that is listened to.
  CodeIndicatorValueNotifier? _notifier;

  ValueListenable<Map<int, String>> get labels => _labels;
  ValueListenable<Map<int, String>> _labels;
  set labels(ValueListenable<Map<int, String>> value) {
    if (identical(_labels, value)) return;
    _listenTo(_labels, value);
    _labels = value;
  }

  CodeLineEditingController get editing => _editing;
  CodeLineEditingController _editing;
  set editing(CodeLineEditingController value) {
    if (identical(_editing, value)) return;
    _editing = value;
    markNeedsPaint();
  }

  ValueListenable<CodeIndicatorValueNotifier?> get lines => _lines;
  ValueListenable<CodeIndicatorValueNotifier?> _lines;
  set lines(ValueListenable<CodeIndicatorValueNotifier?> value) {
    if (identical(_lines, value)) return;
    if (attached) {
      _lines.removeListener(_onLines);
      value.addListener(_onLines);
    }
    _lines = value;
    if (attached) _onLines();
  }

  Listenable get moves => _moves;
  Listenable _moves;
  set moves(Listenable value) {
    if (identical(_moves, value)) return;
    _listenTo(_moves, value);
    _moves = value;
  }

  TextStyle get textStyle => _textStyle;
  TextStyle _textStyle;
  set textStyle(TextStyle value) {
    if (_textStyle == value) return;
    _textStyle = value;
    _dropTexts();
    markNeedsPaint();
  }

  /// Paints at every change of [value] in place of [old].
  void _listenTo(Listenable old, Listenable value) {
    if (!attached) return;
    old.removeListener(markNeedsPaint);
    value.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  void _onLines() {
    _notifier?.removeListener(markNeedsPaint);
    _notifier = _lines.value?..addListener(markNeedsPaint);
    markNeedsPaint();
  }

  void _dropTexts() {
    for (final painter in _painters.values) {
      painter.dispose();
    }
    _painters.clear();
  }

  /// The laid out [label], from now on the one drawn last. The two spaces before it keep it off the
  /// code.
  TextPainter _painterOf(String label) => _painters[label] =
      _painters.remove(label) ??
      (TextPainter(
        text: TextSpan(text: '  $label', style: _textStyle),
        textDirection: TextDirection.ltr,
      )..layout());

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _labels.addListener(markNeedsPaint);
    _moves.addListener(markNeedsPaint);
    _lines.addListener(_onLines);
    // All of them may have changed meanwhile.
    _onLines();
  }

  @override
  void detach() {
    _labels.removeListener(markNeedsPaint);
    _moves.removeListener(markNeedsPaint);
    _lines.removeListener(_onLines);
    _notifier?.removeListener(markNeedsPaint);
    _notifier = null;
    super.detach();
  }

  @override
  void dispose() {
    _dropTexts();
    super.dispose();
  }

  @override
  void systemFontsDidChange() {
    _dropTexts();
    super.systemFontsDidChange();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    final labels = _labels.value;
    final paragraphs = _notifier?.value?.paragraphs;
    // Before the editor's first layout nothing is known about the lines.
    if (labels.isEmpty || paragraphs == null || paragraphs.isEmpty) return;
    final codeLines = _editing.codeLines;
    var line = codeLines.index2lineIndex(paragraphs.first.index);
    if (line < 0 || paragraphs.last.index >= codeLines.length) return;
    final (:left, :right, :bottom, :lineStart, :findPanel) = placeOf();
    final canvas = context.canvas
      ..save()
      ..clipRect(Rect.fromLTRB(left, 0, right, bottom).shift(offset));
    if (findPanel != null) canvas.clipRect(findPanel.shift(offset), clipOp: ui.ClipOp.difference);
    for (final paragraph in paragraphs) {
      if (labels[line] case final label?) {
        // The editor's own x is outdated: scrolled sideways it only paints. The top counts the find
        // panel, and the width the mark of a folded block.
        final at = Offset(lineStart + paragraph.width, paragraph.top);
        if (at.dx < right) _painterOf(label).paint(canvas, offset + at);
      }
      line += codeLines[paragraph.index].lineCount;
    }
    canvas.restore();
    final kept = math.max(CodeClosingLabels.keptTexts, paragraphs.length);
    while (_painters.length > kept) {
      _painters.remove(_painters.keys.first)!.dispose();
    }
  }
}
