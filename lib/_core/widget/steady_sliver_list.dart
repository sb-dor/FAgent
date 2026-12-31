import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// {@template steady_sliver_list}
/// A list for a feed that is scrolled in reverse, with the newest row at the start: what the user
/// reads stays where it is when a row nearer to the start grows, or a new one comes.
///
/// At the start itself nothing is held, so the feed follows its newest row.
/// {@endtemplate}
class SteadySliverList extends SliverMultiBoxAdaptorWidget {
  /// {@macro steady_sliver_list}
  const SteadySliverList({required super.delegate, super.key});

  @override
  SliverMultiBoxAdaptorElement createElement() =>
      SliverMultiBoxAdaptorElement(this, replaceMovedChildren: true);

  @override
  RenderSteadySliverList createRenderObject(BuildContext context) =>
      RenderSteadySliverList(childManager: context as SliverMultiBoxAdaptorElement);
}

/// The render object of [SteadySliverList].
class RenderSteadySliverList extends RenderSliverList {
  /// Creates the render object.
  RenderSteadySliverList({required super.childManager});

  /// The rows that were in sight, the farthest from the start first, with the offset of their far
  /// edge: a row that grows does so away from it.
  final List<(RenderBox, double)> _seen = <(RenderBox, double)>[];

  double _farEdge(RenderBox row) => childScrollOffset(row)! + paintExtentOf(row);

  bool _isLaidOut(RenderBox row) {
    if (row.parent != this) return false;
    final data = row.parentData! as SliverMultiBoxAdaptorParentData;
    return !data.keptAlive && data.layoutOffset != null;
  }

  @override
  void performLayout() {
    super.performLayout();
    final offset = constraints.scrollOffset;
    if (geometry!.scrollOffsetCorrection case final correction?) {
      // The list moved its rows and says by how much, so for the user nothing has moved.
      for (var i = 0; i < _seen.length; i++) {
        _seen[i] = (_seen[i].$1, _seen[i].$2 + correction);
      }
      return;
    }
    if (offset > 0) {
      for (final (row, edge) in _seen) {
        if (!_isLaidOut(row)) continue;
        final moved = _farEdge(row) - edge;
        // Not past the start.
        final correction = moved < -offset ? -offset : moved;
        _remember();
        if (correction.abs() > precisionErrorTolerance) {
          geometry = SliverGeometry(scrollOffsetCorrection: correction);
        }
        return;
      }
    }
    _remember();
  }

  void _remember() {
    _seen.clear();
    final near = constraints.scrollOffset;
    final far = near + constraints.remainingPaintExtent;
    for (var row = lastChild; row != null; row = childBefore(row)) {
      if (childScrollOffset(row)! < far && _farEdge(row) > near) _seen.add((row, _farEdge(row)));
    }
  }

  @override
  void detach() {
    _seen.clear();
    super.detach();
  }
}
