import 'dart:async';

import 'package:{{package}}/_core/glass/glass_setting.dart';

/// Plays the iPhone: says what iOS would.
final class FakeGlassPlatform implements IGlassPlatform {
  final StreamController<GlassConditions> _changes = StreamController<GlassConditions>(sync: true);

  /// iOS answers, or something changed in its settings.
  void tell({bool reducesTransparency = false, bool isWeak = false}) =>
      _changes.add((reducesTransparency: reducesTransparency, isWeak: isWeak));

  @override
  Stream<GlassConditions> conditions() => _changes.stream;
}

/// A started setting on [platform]. The shaders never load under the clock of a test, so it is told
/// that they are there.
GlassSetting startedGlassSetting(FakeGlassPlatform platform) {
  final setting = GlassSetting(
    platform: platform,
    loadShaders: () async {},
    onError: Error.throwWithStackTrace,
  );
  unawaited(setting.start());
  return setting;
}
