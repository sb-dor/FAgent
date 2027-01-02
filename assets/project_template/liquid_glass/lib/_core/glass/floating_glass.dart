import 'package:g1455/g1455.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the glass here shows what is behind it. Else every piece is opaque.
bool isGlassOf(BuildContext context) => GlassTheme.of(context).tier.tier != GlassTier.opaque;

/// A piece of glass, which everything that floats over a page is made of: tabs, buttons, a small
/// player (docs/rules/liquid-glass.md). Where there can be no glass it is opaque, with the same shape.
class FloatingGlass extends StatelessWidget {
  /// Creates a piece of glass with [child] on it.
  const FloatingGlass({required this.child, this.radius = 24, super.key});

  /// The radius of its corners.
  final double radius;

  /// What stands on the glass.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final isLight = theme.brightness == Brightness.light;
    final isGlass = isGlassOf(context);
    final side = switch (isGlass) {
      // Laid over the glass and not added to it, so it is never brighter than white.
      true => BorderSide(color: Color(isLight ? 0xE6FFFFFF : 0x3DFFFFFF), width: .8),
      _ when MediaQuery.highContrastOf(context) => BorderSide(color: ink, width: 2),
      _ => BorderSide(color: theme.colorScheme.outline),
    };
    final corners = BorderRadius.circular(radius);
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: <Widget>[
        if (isGlass)
          Positioned.fill(
            // Other glass would show the shadow a second time.
            child: GlassProxy.hidden(
              child: CustomPaint(
                painter: _ShadowPainter(radius: radius, isLight: isLight),
              ),
            ),
          ),
        // The key keeps the state of the child when the shadow comes or goes.
        KeyedSubtree(
          key: const ValueKey<String>('glass'),
          child: GlassSurface(
            borderRadius: corners,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: ShapeDecoration(
                shape: RoundedSuperellipseBorder(borderRadius: corners, side: side),
              ),
              // It also takes the touches between the buttons, or they would reach the page.
              child: Material(
                type: MaterialType.transparency,
                clipBehavior: Clip.antiAlias,
                shape: RoundedSuperellipseBorder(borderRadius: corners),
                child: Theme(
                  // What is grey elsewhere is ink here.
                  data: theme.copyWith(
                    colorScheme: theme.colorScheme.copyWith(onSurfaceVariant: ink),
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The shadow around the glass, and none under it, where it would be seen through the glass.
class _ShadowPainter extends CustomPainter {
  const _ShadowPainter({required this.radius, required this.isLight});

  final double radius;
  final bool isLight;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RSuperellipse.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    void shadow(double down, double blur, double alpha) => canvas.drawRSuperellipse(
      shape.shift(Offset(0, down)),
      Paint()
        ..color = Colors.black.withValues(alpha: alpha)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
    );
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect((Offset.zero & size).inflate(48))
          ..addRSuperellipse(shape),
      );
    shadow(8, 13, isLight ? .2 : .5);
    shadow(1, 2, isLight ? .14 : .4);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShadowPainter oldDelegate) =>
      radius != oldDelegate.radius || isLight != oldDelegate.isLight;
}
