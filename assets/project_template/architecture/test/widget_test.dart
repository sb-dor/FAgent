import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:{{package}}/_core/localization/localization.dart';
import 'package:{{package}}/home/widgets/home_screen.dart';
import 'package:{{package}}/initialization/models/dependencies.dart';
import 'package:{{package}}/initialization/widget/app.dart';

/// The app does not read the preferences yet, so the test needs no platform storage.
class _FakePreferences implements SharedPreferencesWithCache {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('the app shows its title', (tester) async {
    final dependencies = Dependencies()..sharedPreferences = _FakePreferences();

    await tester.pumpWidget(dependencies.inject(child: const App()));
    await tester.pumpAndSettle();

    final title = Localization.of(tester.element(find.byType(HomeScreen))).appTitle;
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('the app is dark when the phone is', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final dependencies = Dependencies()..sharedPreferences = _FakePreferences();

    await tester.pumpWidget(dependencies.inject(child: const App()));
    await tester.pumpAndSettle();

    expect(Theme.of(tester.element(find.byType(HomeScreen))).brightness, Brightness.dark);
  });
}
