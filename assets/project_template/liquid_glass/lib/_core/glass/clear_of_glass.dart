import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Around a row of a list: when the Tab key or a screen reader goes to it, the list scrolls it clear
/// of the glass, which covers [top] and [bottom] of the list.
class ClearOfGlass extends SingleChildRenderObjectWidget {
  /// Creates the wrapper of a row.
  const ClearOfGlass({
    required this.top,
    required this.bottom,
    required Widget super.child,
    super.key,
  });

  /// How much of the list the glass at the top covers.
  final double top;

  /// How much of the list the glass at the bottom covers.
  final double bottom;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderClearOfGlass(top, bottom);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderClearOfGlass)
        ..top = top
        ..bottom = bottom;
}

/// Stands before the list for whoever asks how far to scroll, and asks the list for a larger place.
class _RenderClearOfGlass extends RenderProxyBox implements RenderAbstractViewport {
  _RenderClearOfGlass(this.top, this.bottom);

  // Read only when something is to be shown: a change needs no layout.
  double top;
  double bottom;

  Rect _clear(RenderObject target, Rect? rect) {
    final place = MatrixUtils.transformRect(
      target.getTransformTo(this),
      rect ?? target.paintBounds,
    );
    return Rect.fromLTRB(place.left, place.top - top, place.right, place.bottom + bottom);
  }

  /// For the focus.
  @override
  RevealedOffset getOffsetToReveal(
    RenderObject target,
    double alignment, {
    Rect? rect,
    Axis? axis,
  }) =>
      RenderAbstractViewport.of(parent)
          .getOffsetToReveal(this, alignment, rect: _clear(target, rect), axis: axis);

  /// For a screen reader.
  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) => super.showOnScreen(
    descendant: this,
    rect: _clear(descendant ?? this, rect),
    duration: duration,
    curve: curve,
  );
}
