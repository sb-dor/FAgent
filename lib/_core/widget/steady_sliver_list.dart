import 'dart:math' as math;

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

  /// The scroll offset [_seen] belongs to.
  double _offset = 0;

  /// The first row of [_seen], by its place in the list and its far edge. When more came than the
  /// window holds, the row itself is dropped while the list is laid out and has to be found again.
  (int, double)? _target;

  /// How often this frame was laid out again, for whichever reason.
  int _rounds = 0;

  /// The viewport gives up after ten layouts in one frame, and then paints nothing. The last ones
  /// are left to the list itself.
  static const int _maxRounds = 6;

  /// The rows stand where they should. The one that was held may be dropped by the very move that
  /// put it there: it must not be searched for again.
  bool _isHeld = false;

  @override
  void performLayout() {
    for (final (row, edge) in _seen) {
      if (row.parent != this || (row.parentData! as SliverMultiBoxAdaptorParentData).keptAlive) {
        continue;
      }
      _target = (indexOf(row), edge);
      break;
    }
    super.performLayout();
    // After rows came at the start their neighbours keep their old offsets, so the way back to the
    // start is short of some rows. Who is at the start stays there: each layout puts one of them in.
    while (constraints.scrollOffset == 0 && geometry!.scrollOffsetCorrection != null) {
      super.performLayout();
    }
    if (geometry!.scrollOffsetCorrection case final correction?) {
      // The list moved its rows and says by how much, so for the user nothing has moved.
      _rounds++;
      _shift(correction);
      return;
    }
    final correction = _rounds < _maxRounds ? _correction() : null;
    if (correction == null) {
      _remember();
    } else {
      _rounds++;
      geometry = SliverGeometry(scrollOffsetCorrection: correction);
    }
  }

  void _shift(double correction) {
    _offset += correction;
    for (var i = 0; i < _seen.length; i++) {
      _seen[i] = (_seen[i].$1, _seen[i].$2 + correction);
    }
    if (_target case (final index, final edge)) _target = (index, edge + correction);
  }

  /// How far to scroll so that the rows in sight stand where they stood; `null` when they do.
  double? _correction() {
    final offset = constraints.scrollOffset;
    if (offset <= 0) return null;
    for (final (row, edge) in _seen) {
      if (_isLaidOut(row)) return _hold(row, edge);
    }
    if (_isHeld) return null;
    final target = _target;
    // Scrolled to another place: there is nothing to hold.
    if (target == null || (offset - _offset).abs() > constraints.viewportMainAxisExtent) {
      return null;
    }
    final (index, edge) = target;
    final (first, last) = (firstChild, lastChild);
    if (first == null || last == null) return null;
    for (RenderBox? row = first; row != null; row = childAfter(row)) {
      if (indexOf(row) == index) return _hold(row, edge);
    }
    // As far as the rows here are high on average.
    final height =
        (_farEdge(last) - childScrollOffset(first)!) / (indexOf(last) - indexOf(first) + 1);
    final rows = index > indexOf(last) ? index - indexOf(last) : index - indexOf(first);
    final least = constraints.viewportMainAxisExtent / 2;
    final way = math.max(rows.abs() * height, least) * rows.sign;
    final correction = way < -offset ? -offset : way;
    _shift(correction);
    return correction;
  }

  /// Keeps the far edge of [row] where it was, at [edge].
  double? _hold(RenderBox row, double edge) {
    final offset = constraints.scrollOffset;
    final moved = _farEdge(row) - edge;
    if (moved.abs() <= precisionErrorTolerance) return null;
    // Not past the start.
    final correction = moved < -offset ? -offset : moved;
    _seen
      ..clear()
      ..add((row, _farEdge(row)));
    _offset = offset + correction;
    _isHeld = true;
    return correction;
  }

  void _remember() {
    _seen.clear();
    _target = null;
    _rounds = 0;
    _isHeld = false;
    final near = _offset = constraints.scrollOffset;
    final far = near + constraints.remainingPaintExtent;
    for (var row = lastChild; row != null; row = childBefore(row)) {
      if (childScrollOffset(row)! < far && _farEdge(row) > near) _seen.add((row, _farEdge(row)));
    }
  }

  @override
  void detach() {
    _seen.clear();
    _target = null;
    super.detach();
  }
}
