import 'package:control/control.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/app_zoom.dart';
import 'package:flutter_code_agent/app_close/widgets/app_close_guard.dart';
import 'package:flutter_code_agent/app_settings/controller/app_settings_controller.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/crash_reports/widgets/crash_reports_config_widget.dart';
import 'package:flutter_code_agent/hub_notices/widgets/hub_notices_listener.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

/// {@template app}
/// App widgets.
/// {@endtemplate}
class App extends StatefulWidget {
  /// {@macro app}
  const App({super.key});

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  late final _settings = AppSettingsConfigInhWidget.of(context).controller;

  @override
  Widget build(BuildContext context) => StateConsumer<AppSettingsController, AppSettingsState>(
    controller: _settings,
    // Only the theme mode and the language show in MaterialApp; a panel setting must not rebuild
    // it (and the whole window with it).
    buildWhen: (previous, current) =>
        previous.settings.themeMode != current.settings.themeMode ||
        previous.settings.locale != current.settings.locale,
    builder: (context, state, _) => _buildApp(),
  );

  Widget _buildApp() => MaterialApp(
    onGenerateTitle: (context) => Localization.of(context).appTitle,
    debugShowCheckedModeBanner: false,

    // Localizations
    localizationsDelegates: const <LocalizationsDelegate<Object?>>[
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      Localization.delegate,
    ],
    supportedLocales: Localization.supportedLocales,
    locale: _settings.settings.locale,

    // Theme
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    themeMode: _settings.settings.themeMode,

    home: const CrashReportsConfigWidget(
      child: AppCloseGuard(child: HubNoticesListener(child: WorkspaceConfigWidget())),
    ),
    // The system text size, kept within the range the layout was checked at.
    builder: (context, child) => MediaQuery.withClampedTextScaling(
      minScaleFactor: 1,
      maxScaleFactor: 1.5,
      child: ListenableBuilder(
        listenable: _settings,
        builder: (context, child) => AppZoom(zoom: _settings.settings.zoom, child: child!),
        child: child ?? const SizedBox.shrink(),
      ),
    ),
  );
}
