import 'dart:math' as math;

import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/app_zoom.dart';
import 'package:flutter_code_agent/_core/widget/segmented_control.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/app_settings/widgets/settings_row.dart';
import 'package:material_ui/material_ui.dart';

/// {@template appearance_settings_section}
/// The "Appearance" section of Settings: the theme, the size, and the density of the chat feed and how
/// much of the agent's work it shows.
/// {@endtemplate}
class AppearanceSettingsSection extends StatelessWidget {
  /// {@macro appearance_settings_section}
  const AppearanceSettingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final controller = AppSettingsConfigInhWidget.of(context).controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final settings = controller.settings;
        return SettingsCard(
          children: <Widget>[
            SettingsRow(
              label: localization.settingsTheme,
              control: SegmentedControl<ThemeMode>(
                segments: <(ThemeMode, String)>[
                  (ThemeMode.system, localization.settingsThemeSystem),
                  (ThemeMode.light, localization.settingsThemeLight),
                  (ThemeMode.dark, localization.settingsThemeDark),
                ],
                selected: settings.themeMode,
                onChanged: (mode) => controller.update((s) => s.copyWith(themeMode: mode)),
              ),
            ),
            SettingsRow(
              label: localization.settingsZoom,
              hint: localization.settingsZoomHint,
              control: _ZoomControl(
                settings: settings,
                onChanged: (zoom) => controller.update((s) => s.copyWith(zoom: zoom)),
              ),
            ),
            SettingsRow(
              label: localization.settingsDensity,
              hint: localization.settingsDensityHint,
              control: SegmentedControl<FeedDensity>(
                segments: <(FeedDensity, String)>[
                  (FeedDensity.comfortable, localization.settingsDensityComfortable),
                  (FeedDensity.compact, localization.settingsDensityCompact),
                ],
                selected: settings.feedDensity,
                onChanged: (density) => controller.update((s) => s.copyWith(feedDensity: density)),
              ),
            ),
            SettingsRow(
              label: localization.feedView,
              hint: localization.feedViewHint,
              control: SegmentedControl<FeedView>(
                segments: <(FeedView, String)>[
                  (FeedView.normal, localization.feedViewNormal),
                  (FeedView.everything, localization.feedViewEverything),
                  (FeedView.answers, localization.feedViewAnswers),
                ],
                selected: settings.feedView,
                onChanged: (view) => controller.update((s) => s.copyWith(feedView: view)),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// `− 110 % +`; a click on the number brings the usual size back.
class _ZoomControl extends StatelessWidget {
  const _ZoomControl({required this.settings, required this.onChanged});

  final AppSettings settings;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final limit = AppZoom.limitOf(context);
    Widget step(IconData icon, String tooltip, int steps) {
      final next = settings.zoomBy(steps, limit: limit);
      return IconButton(
        icon: Icon(icon, size: 16),
        tooltip: tooltip,
        onPressed: next == settings.zoom ? null : () => onChanged(next),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        step(Icons.remove, localization.settingsZoomOut, -1),
        TextButton(
          onPressed: settings.zoom == 1 ? null : () => onChanged(1),
          child: Text('${(math.min(settings.zoom, limit) * 100).round()} %'),
        ),
        step(Icons.add, localization.settingsZoomIn, 1),
      ],
    );
  }
}
