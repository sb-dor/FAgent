import 'dart:math' as math;

import 'package:flutter_code_agent/_core/dart_analysis/models/dart_signature.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/markdown_style.dart';
import 'package:flutter_code_agent/code_view/controller/code_signature_controller.dart';
import 'package:flutter_code_agent/code_view/widgets/code_caret_place.dart';
import 'package:flutter_code_agent/code_view/widgets/code_hover_card.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

/// {@template code_signature_card}
/// The parameter hints of a call: its [signature] in code font with the current parameter in bold
/// and the accent color, and the first paragraph of the documentation. Looks like [CodeHoverCard].
/// {@endtemplate}
class CodeSignatureCard extends StatelessWidget {
  /// {@macro code_signature_card}
  const CodeSignatureCard({required this.signature, super.key});

  /// What the card shows.
  final DartSignature signature;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final code = AppText.mono(context, size: 12).copyWith(color: colors.text);
    final label = signature.label;
    final (start, end) = switch (signature.active) {
      final int active => signature.parameters[active],
      null => (0, 0),
    };
    return CodeCardSurface(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(text: label.substring(0, start)),
                  // An empty range is a parameter the label does not name.
                  if (end > start)
                    TextSpan(
                      text: label.substring(start, end),
                      // The heaviest JetBrains Mono we ship is Medium: weight alone hardly shows.
                      style: TextStyle(fontWeight: FontWeight.w700, color: colors.accent),
                    ),
                  TextSpan(text: label.substring(end)),
                ],
              ),
              style: code,
            ),
            if (signature.documentation case final documentation?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: MarkdownBody(
                  data: documentation,
                  styleSheet: appMarkdownStyle(context).copyWith(
                    p: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.text),
                    code: code,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// {@template code_signature_overlay}
/// Puts the [CodeSignatureCard] of [controller] at the caret: above the line, below it when there
/// is no room above. An open completion list keeps its side: the card takes the other one, and is
/// hidden while it does not fit there. It is hidden too while the line is out of view. A click
/// outside the editor closes it.
/// {@endtemplate}
class CodeSignatureOverlay extends StatelessWidget {
  /// {@macro code_signature_overlay}
  const CodeSignatureOverlay({
    required this.controller,
    required this.moves,
    required this.placeIn,
    required this.listHeight,
    super.key,
  });

  /// The parameter hints of the tab.
  final CodeSignatureController controller;

  /// Notifies when the caret may be elsewhere on the screen or [listHeight] another one: the text,
  /// the scroll, the find panel, the completion list.
  final Listenable moves;

  /// The place at the caret in the overlay's box; `null` without an editor on the screen.
  final CodeCaretPlace? Function(RenderBox overlay) placeIn;

  /// Height of the open completion list; `null` without one.
  final double? Function() listHeight;

  @override
  Widget build(BuildContext context) => CodeEditorTapRegion(
    onTapOutside: (_) => controller.dismiss(),
    child: ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[controller, moves]),
      builder: (context, _) {
        final signature = controller.signature;
        final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
        final place = overlay == null ? null : placeIn(overlay);
        if (signature == null || place == null || !place.isLineInView) {
          return const SizedBox.shrink();
        }
        return CustomSingleChildLayout(
          delegate: _CodeSignatureLayout(place, listHeight()),
          child: CodeSignatureCard(signature: signature),
        );
      },
    ),
  );
}

/// Places the card by its real height, see [CodeSignatureOverlay].
class _CodeSignatureLayout extends SingleChildLayoutDelegate {
  const _CodeSignatureLayout(this.place, this.listHeight);

  final CodeCaretPlace place;
  final double? listHeight;

  double get _above => math.max(0, place.caret.top - place.view.top);

  double _below(double height) => math.max(0, height - place.caret.bottom);

  /// As high as the larger side, so the card always fits on one of them; the rest scrolls. As wide
  /// as there is room right of the editor's left edge.
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => BoxConstraints(
    maxWidth: math.max(0, constraints.maxWidth - math.max(0, place.view.left)),
    maxHeight: math.max(_above, _below(constraints.maxHeight)),
  );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final fitsAbove = childSize.height <= _above;
    final fitsBelow = childSize.height <= _below(size.height);
    final (above, visible) = switch (listHeight) {
      null => (fitsAbove, true),
      final list when place.isListBelow(list, size) => (true, fitsAbove),
      _ => (false, fitsBelow),
    };
    // Past the bottom edge, where the overlay draws nothing.
    if (!visible) return Offset(0, size.height);
    return Offset(
      place.cardLeft(childSize.width, size),
      above ? place.caret.top - childSize.height : place.caret.bottom,
    );
  }

  @override
  bool shouldRelayout(_CodeSignatureLayout oldDelegate) =>
      oldDelegate.place != place || oldDelegate.listHeight != listHeight;
}
