import 'package:flutter/rendering.dart';

/// Where a box is in the window.
extension GlobalRect on RenderBox {
  /// The box in global coordinates, as large as it is drawn: the window can be zoomed.
  Rect get globalRect => MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);
}
