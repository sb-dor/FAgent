import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/code_view/controller/code_document.dart';
import 'package:re_editor/re_editor.dart';

/// Where the caret is in the overlay, as high as its line, and the part of the editor that shows
/// text ([view], without the find panel).
typedef CodeCaretPlace = ({Rect caret, Rect view});

/// {@template code_metrics}
/// Sizes of code in [style]. What was measured last is kept: the list and the hints ask for the
/// place of the same caret in one frame, and a line is as high for every caret.
/// {@endtemplate}
class CodeMetrics {
  /// {@macro code_metrics}
  CodeMetrics(this.style);

  /// The style of the code.
  final TextStyle style;

  /// Size of one character of the monospace font, as high as a line.
  late final Size character = _measure('M');

  String? _text;
  double _width = 0;

  /// How often text was laid out.
  @visibleForTesting
  int layouts = 0;

  /// Width of [text] in one line.
  double widthOf(String text) {
    if (text != _text) {
      _width = _measure(text).width;
      _text = text;
    }
    return _width;
  }

  Size _measure(String text) {
    layouts++;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final size = painter.size;
    painter.dispose();
    return size;
  }
}

/// The place of the caret of [document] in [overlay], for an [editor] without word wrap: its
/// [gutter] of line numbers, the [metrics] of the code, [padding] around it, [topInset] of a panel
/// above it (find), scrolled by [scroll]. `null` while the editor is not on the screen.
CodeCaretPlace? codeCaretPlace(
  CodeDocument document, {
  required RenderBox? overlay,
  required RenderBox? editor,
  required RenderBox? gutter,
  required CodeMetrics metrics,
  required double padding,
  required double topInset,
  required CodeScrollController scroll,
}) {
  if (editor == null || overlay == null || !editor.attached) return null;
  final editing = document.editing;
  final selection = editing.selection;
  final line = editing.codeLines[selection.extentIndex].text;
  final prefix = line.substring(0, selection.extentOffset.clamp(0, line.length));
  final lineHeight = metrics.character.height;
  final vertical = scroll.verticalScroller;
  final horizontal = scroll.horizontalScroller;
  final x =
      (gutter?.size.width ?? 0) +
      padding +
      metrics.widthOf(prefix) -
      (horizontal.hasClients ? horizontal.offset : 0);
  final y =
      padding +
      topInset +
      selection.extentIndex * lineHeight -
      (vertical.hasClients ? vertical.offset : 0);
  Offset toOverlay(Offset local) => overlay.globalToLocal(editor.localToGlobal(local));
  return (
    caret: toOverlay(Offset(x, y)) & Size(0, lineHeight),
    view: Rect.fromPoints(
      toOverlay(Offset(0, topInset)),
      toOverlay(editor.size.bottomRight(Offset.zero)),
    ),
  );
}

/// Where the completion list goes at a [CodeCaretPlace], and whether its line can be seen.
extension CodeCaretPlacement on CodeCaretPlace {
  /// Whether any of the caret's line is in the editor's view.
  bool get isLineInView => caret.bottom > view.top && caret.top < view.bottom;

  /// Whether a list of [height] goes under the line in an [overlay] of that size; above it when
  /// there is no room below.
  bool isListBelow(double height, Size overlay) => caret.bottom + height <= overlay.height;

  /// The top left of a list of size [list] in an [overlay] of that size.
  Offset listPosition(Size list, Size overlay) {
    final top = isListBelow(list.height, overlay) ? caret.bottom : caret.top - list.height;
    return Offset(
      caret.left.clamp(0, overlay.width - list.width),
      top.clamp(0, overlay.height - list.height),
    );
  }

  /// The left edge of a card of [width] in an [overlay] of that size: at the caret, but not left of
  /// the editor.
  double cardLeft(double width, Size overlay) {
    final least = math.max<double>(0, view.left);
    return caret.left.clamp(least, math.max(least, overlay.width - width));
  }
}
