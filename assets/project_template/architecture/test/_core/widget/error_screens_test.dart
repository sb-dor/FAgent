import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:{{package}}/_core/localization/localization.dart';
import 'package:{{package}}/_core/widget/app_error.dart';
import 'package:{{package}}/_core/widget/not_found_screen.dart';

void main() {
  /// Sets the language of the device to Russian for one test.
  void inRussian(WidgetTester tester) {
    tester.platformDispatcher.localesTestValue = const <Locale>[Locale('ru')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  }

  testWidgets('NotFoundScreen speaks the language of the app', (tester) async {
    inRussian(tester);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const <LocalizationsDelegate<Object?>>[
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          Localization.delegate,
        ],
        supportedLocales: Localization.supportedLocales,
        home: const NotFoundScreen(),
      ),
    );

    expect(find.text('Не найдено'), findsOneWidget);
    expect(find.text('Здесь ничего нет'), findsOneWidget);
  });

  testWidgets('AppError hides the error from the user', (tester) async {
    inRussian(tester);
    await tester.pumpWidget(AppError(error: StateError('secret'), showDetails: false));

    expect(find.text('Что-то пошло не так'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
  });

  testWidgets('AppError shows the error to the developer', (tester) async {
    await tester.pumpWidget(AppError(error: StateError('secret'), showDetails: true));

    expect(find.textContaining('secret'), findsOneWidget);
  });
}
