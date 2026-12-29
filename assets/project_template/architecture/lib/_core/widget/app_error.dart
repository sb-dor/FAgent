import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:{{package}}/_core/localization/localization.dart';

/// {@template app_error}
/// Shown instead of the app when initialization fails: a short text for the user, and the error
/// itself only for the developer. The startup has already reported it.
/// {@endtemplate}
class AppError extends StatelessWidget {
  /// {@macro app_error}
  const AppError({this.error, this.showDetails = kDebugMode, super.key});

  /// Error
  final Object? error;

  /// Whether [error] is shown: in debug builds.
  final bool showDetails;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    localizationsDelegates: const <LocalizationsDelegate<Object?>>[
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      Localization.delegate,
    ],
    supportedLocales: Localization.supportedLocales,
    theme: View.of(context).platformDispatcher.platformBrightness == Brightness.dark
        ? ThemeData.dark(useMaterial3: true)
        : ThemeData.light(useMaterial3: true),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  Localization.of(context).somethingWentWrong,
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(Localization.of(context).tryAgainLater, textAlign: TextAlign.center),
                if (showDetails && error != null) ...<Widget>[
                  const SizedBox(height: 16),
                  Flexible(child: SingleChildScrollView(child: SelectableText('$error'))),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
