import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Whether this device has glass at all: iPhone and iPad. The one place that says so
/// (docs/rules/liquid-glass.md).
bool get hasGlass => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// What iOS says about glass: whether Reduce Transparency is on, and whether the graphics chip is too
/// weak.
typedef GlassConditions = ({bool reducesTransparency, bool isWeak});

/// Where the conditions of glass come from. An interface, so that a test can play the iPhone.
abstract interface class IGlassPlatform {
  /// The conditions now, and after every change.
  Stream<GlassConditions> conditions();
}

/// [IGlassPlatform] of iOS: `GlassConditions` in `ios/Runner/AppDelegate.swift`.
final class GlassPlatform implements IGlassPlatform {
  /// Creates the platform.
  const GlassPlatform();

  static const EventChannel _channel = EventChannel('app/glass');

  @override
  Stream<GlassConditions> conditions() => _channel.receiveBroadcastStream().map(
    (event) => switch (event) {
      {'reducesTransparency': final bool reducesTransparency, 'isWeak': final bool isWeak} => (
        reducesTransparency: reducesTransparency,
        isWeak: isWeak,
      ),
      _ => throw FormatException('Not the conditions of glass', event),
    },
  );
}

/// Whether the panels are glass now. They are opaque until all that glass needs is there.
final class GlassSetting with ChangeNotifier {
  /// Creates the setting; [start] begins to listen.
  GlassSetting({required this._platform, required this._loadShaders, required this._onError});

  final IGlassPlatform _platform;
  final Future<void> Function() _loadShaders;
  final void Function(Object error, StackTrace stackTrace) _onError;

  StreamSubscription<GlassConditions>? _subscription;
  GlassConditions? _conditions;
  bool _hasShaders = false;
  bool _isGlass = false;

  /// Whether the panels are glass now.
  bool get isGlass => _isGlass;

  /// Listens to iOS and loads the shaders. Nothing waits for it: the first page has opaque panels.
  Future<void> start() async {
    _subscription = _platform.conditions().listen((conditions) {
      _conditions = conditions;
      _tell();
    }, onError: _onError);
    try {
      await _loadShaders();
      _hasShaders = true;
      _tell();
    } on Object catch (error, stackTrace) {
      _onError(error, stackTrace);
    }
  }

  void _tell() {
    final isGlass = switch (_conditions) {
      (reducesTransparency: false, isWeak: false) => _hasShaders,
      _ => false,
    };
    // The shaders may come after the end.
    if (isGlass == _isGlass || _subscription == null) return;
    _isGlass = isGlass;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    super.dispose();
  }
}
