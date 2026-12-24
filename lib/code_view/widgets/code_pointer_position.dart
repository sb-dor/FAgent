import 'dart:ui';

import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';
import 'package:flutter_code_agent/code_view/widgets/code_caret_place.dart';
import 'package:re_editor/re_editor.dart';

/// The document position under [local] (relative to the editor's box) in an editor without word
/// wrap: the [metrics] of its text, [gutterWidth] of line numbers, [padding] around the text,
/// [topInset] of a panel above it (find), scrolled by [scrollX] and [scrollY]. A folded block above
/// counts its hidden lines. `null` over the line numbers or the panel, left of the text, past the end of a
/// line or below the last one.
LspPosition? codePositionAt(
  CodeLineEditingController editing,
  Offset local, {
  required double gutterWidth,
  required CodeMetrics metrics,
  required double padding,
  double scrollX = 0,
  double scrollY = 0,
  double topInset = 0,
}) {
  final Size(width: charWidth, height: lineHeight) = metrics.character;
  if (charWidth <= 0 || lineHeight <= 0) return null;
  // Scrolled code goes on under both.
  if (local.dx < gutterWidth || local.dy < topInset) return null;
  final x = local.dx - gutterWidth - padding + scrollX;
  final y = local.dy - padding - topInset + scrollY;
  if (x < 0 || y < 0) return null;
  final row = (y / lineHeight).floor();
  final codeLines = editing.codeLines;
  if (row >= codeLines.length) return null;
  final column = metrics.columnAt(codeLines[row].text, x);
  if (column == null) return null;
  final line = codeLines.index2lineIndex(row);
  return LspPosition(line: line < 0 ? row : line, character: column);
}

/// The rectangle of [range], which is on one line, relative to the editor's box and as high as its
/// line: the inverse of [codePositionAt], with the same parameters. It can be outside the box or
/// under a panel. `null` when a folded block hides the line, or the text has no such place.
Rect? codeRangeRect(
  CodeLineEditingController editing,
  LspRange range, {
  required double gutterWidth,
  required CodeMetrics metrics,
  required double padding,
  double scrollX = 0,
  double scrollY = 0,
  double topInset = 0,
}) {
  final LspRange(:start, :end) = range;
  if (start.line != end.line) return null;
  final codeLines = editing.codeLines;
  final row = codeLines.lineIndex2Index(start.line);
  if (row.index < 0 || row.chunkIndex >= 0) return null;
  final edges = metrics.edgesOf(codeLines[row.index].text, start.character, end.character);
  if (edges == null) return null;
  final lineHeight = metrics.character.height;
  return Rect.fromLTWH(
    gutterWidth + padding + edges.left - scrollX,
    topInset + padding + row.index * lineHeight - scrollY,
    edges.right - edges.left,
    lineHeight,
  );
}
