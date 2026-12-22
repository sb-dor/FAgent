import 'package:flutter_code_agent/_core/constant/window_constants.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:material_ui/material_ui.dart';

/// {@template pane_divider}
/// A line between two panes, [kPaneDividerWidth] wide, that is dragged sideways to resize them.
/// {@endtemplate}
class PaneDivider extends StatelessWidget {
  /// {@macro pane_divider}
  const PaneDivider({required this.onDrag, this.onDragEnd, super.key});

  /// Called with the horizontal distance of every step of a drag.
  final ValueChanged<double> onDrag;

  /// Called when a drag ends or is cancelled.
  final VoidCallback? onDragEnd;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.resizeColumn,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (details) => onDrag(details.delta.dx),
      onHorizontalDragEnd: (_) => onDragEnd?.call(),
      onHorizontalDragCancel: onDragEnd,
      child: SizedBox(
        width: kPaneDividerWidth,
        child: Center(child: VerticalDivider(width: 1, color: context.colors.border)),
      ),
    ),
  );
}
