import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/_core/constant/window_constants.dart';

/// {@template app_zoom}
/// The window drawn [zoom] times larger, as a browser does with a page: [child] is laid out in the
/// room that is left at that size. It is never drawn so large that less than [kMinWindowSize] is
/// left. Global positions stay those of the window.
/// {@endtemplate}
class AppZoom extends StatelessWidget {
  /// {@macro app_zoom}
  const AppZoom({required this.zoom, required this.child, super.key});

  /// 1 is the usual size.
  final double zoom;

  /// The whole window.
  final Widget child;

  /// The zoom around [context], 1 without an [AppZoom].
  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ZoomScope>()?.zoom ?? 1;

  /// The largest zoom the window around [context] has room for.
  static double limitOf(BuildContext context) =>
      _limitOf(MediaQuery.sizeOf(context) * AppZoom.of(context));

  static double _limitOf(Size window) => math.max(
    1,
    math.min(window.width / kMinWindowSize.width, window.height / kMinWindowSize.height),
  );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final zoom = math.min(this.zoom, _limitOf(media.size));
    final size = media.size / zoom;
    // The same widgets at every zoom, 1 too: the state of the window must outlive a change.
    return FittedBox(
      fit: BoxFit.fill,
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(
        size: size,
        child: MediaQuery(
          data: media.copyWith(
            size: size,
            devicePixelRatio: media.devicePixelRatio * zoom,
            padding: media.padding / zoom,
            viewPadding: media.viewPadding / zoom,
            viewInsets: media.viewInsets / zoom,
          ),
          child: _ZoomScope(zoom: zoom, child: child),
        ),
      ),
    );
  }
}

class _ZoomScope extends InheritedWidget {
  const _ZoomScope({required this.zoom, required super.child});

  final double zoom;

  @override
  bool updateShouldNotify(_ZoomScope oldWidget) => zoom != oldWidget.zoom;
}
