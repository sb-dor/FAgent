import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:ui/ui.dart' show AppThemeData;
// {{#liquid_glass}}
import 'package:{{package}}/_core/glass/glass_panels_host.dart';
// {{/liquid_glass}}
import 'package:{{package}}/_core/localization/localization.dart';
import 'package:{{package}}/home/widgets/home_screen.dart';
// {{#liquid_glass}}
import 'package:{{package}}/initialization/models/dependencies.dart';
// {{/liquid_glass}}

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
  @override
  Widget build(BuildContext context) => MaterialApp(
    onGenerateTitle: (context) => Localization.of(context).appTitle,
    debugShowCheckedModeBanner: false,

    // The phone or the computer says which one (packages/ui/lib/src/theme).
    theme: AppThemeData.light(),
    darkTheme: AppThemeData.dark(),

    // Localizations
    localizationsDelegates: const <LocalizationsDelegate<Object?>>[
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      Localization.delegate,
    ],
    supportedLocales: Localization.supportedLocales,

    // {{#liquid_glass}}
    // Above the navigator, so that menus, sheets and questions are glass too.
    builder: (context, child) =>
        GlassPanelsHost(setting: Dependencies.of(context).glass, child: child!),

    // {{/liquid_glass}}
    home: const HomeScreen(),
  );
}
