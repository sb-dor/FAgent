import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';

/// Where a link is in the editor's box: the [name], as high as its line, and the top left of the
/// [code], which goes on to the bottom right.
typedef CodeLinkPlace = ({Rect name, Offset code});

/// {@template code_link_line}
/// Draws the line under the [link] over the editor, never over the line numbers or the find panel.
/// The editor does not know of it, so it lays nothing out for a link.
/// {@endtemplate}
class CodeLinkLine extends CustomPainter {
  /// {@macro code_link_line}
  CodeLinkLine({
    required this.link,
    required this.placeOf,
    required this.baseline,
    required this.color,
    required Listenable moves,
  }) : super(repaint: Listenable.merge(<Listenable>[link, moves]));

  /// The name that looks like a link.
  final ValueListenable<LspRange?> link;

  /// Where a name is now; `null` when it is hidden.
  final CodeLinkPlace? Function(LspRange link) placeOf;

  /// The text's baseline, from the top of its line.
  final double baseline;

  /// The color of the line.
  final Color color;

  /// How far the line is below the baseline.
  static const double gap = 2;

  /// How thick the line is.
  static const double thickness = 1;

  @override
  void paint(Canvas canvas, Size size) {
    final range = link.value;
    final place = range == null ? null : placeOf(range);
    if (place == null) return;
    final (:name, :code) = place;
    canvas
      ..save()
      ..clipRect(Rect.fromPoints(code, size.bottomRight(Offset.zero)))
      ..drawRect(
        Rect.fromLTWH(name.left, name.top + baseline + gap, name.width, thickness),
        Paint()..color = color,
      )
      ..restore();
  }

  /// The pointer goes through to the editor.
  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(CodeLinkLine oldDelegate) =>
      color != oldDelegate.color ||
      baseline != oldDelegate.baseline ||
      !identical(link, oldDelegate.link);
}
