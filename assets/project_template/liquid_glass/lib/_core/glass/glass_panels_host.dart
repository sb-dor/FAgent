import 'package:g1455/g1455.dart';
import 'package:material_ui/material_ui.dart';
import 'package:{{package}}/_core/glass/glass_setting.dart';

/// The one host of all glass: it takes the picture of the page that every piece shows. It stands in
/// the `builder` of `MaterialApp`, above the navigator, so that menus and questions find it too
/// (docs/rules/liquid-glass.md).
class GlassPanelsHost extends StatelessWidget {
  /// Creates the host above [child].
  const GlassPanelsHost({required this.setting, required this.child, super.key});

  /// Whether the panels are glass now; `null` where the app has no glass, and no host.
  final GlassSetting? setting;

  /// The pages of the app.
  final Widget child;

  // The rim of the package glares on an iPhone (issue 54): FloatingGlass draws its own.
  // `copyWith` keeps the name of the finish, by which the package knows how finely to read the page.
  static final GlassFinish _light = GlassFinish.regularLight.copyWith(rim: const Color(0x00000000));
  static final GlassFinish _night = GlassFinish.regularDark.copyWith(rim: const Color(0x00000000));

  @override
  Widget build(BuildContext context) {
    final setting = this.setting;
    if (setting == null) return child;
    return ListenableBuilder(
      listenable: setting,
      child: child,
      builder: (context, child) {
        final theme = Theme.of(context);
        return GlassHost(
          // By the theme of the app, which may differ from that of the phone.
          finish: theme.brightness == Brightness.light ? _light : _night,
          // What an opaque panel takes its colour from. Without it the panel is too dark.
          backdrop: theme.colorScheme.surface,
          // FloatingGlass draws the line for that itself.
          highContrast: false,
          tier: GlassTierPolicy(
            reduceTransparency: !setting.isGlass || MediaQuery.highContrastOf(context),
          ).choose(),
          child: child!,
        );
      },
    );
  }
}
