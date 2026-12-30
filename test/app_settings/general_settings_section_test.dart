import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_code_agent/agents/widgets/agents_config_widget.dart';
import 'package:flutter_code_agent/app_settings/controller/app_settings_controller.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/app_settings/widgets/general_settings_section.dart';
import 'package:flutter_code_agent/app_settings/widgets/settings_row.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/snippets/widgets/snippets_config_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;

  /// Lets drift's real-async work finish, then rebuilds.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<AppSettingsController> pump(WidgetTester tester, Locale locale) async {
    useDesktopView(tester);
    dependencies = testDependencies();
    await tester.pumpWidget(
      testApp(
        const SnippetsConfigWidget(
          child: AgentsConfigWidget(child: SingleChildScrollView(child: GeneralSettingsSection())),
        ),
        dependencies: dependencies,
        withSettings: true,
        locale: locale,
      ),
    );
    await settle(tester);
    return AppSettingsConfigInhWidget.of(tester.element(find.byType(GeneralSettingsSection)))
        .controller;
  }

  for (final (locale, label, hint) in const <(Locale, String, String)>[
    (
      Locale('en'),
      'Closing labels',
      'Gray notes in Dart code that say which widget a bracket closes',
    ),
    (
      Locale('ru'),
      'Подписи закрывающих скобок',
      'Серые подписи в коде Dart: какой виджет закрывает скобка',
    ),
  ]) {
    testWidgets('the switch for closing labels ($locale)', (tester) async {
      final controller = await pump(tester, locale);
      final row = find.widgetWithText(SettingsRow, label);
      final control = find.descendant(of: row, matching: find.byType(Switch));
      expect(find.descendant(of: row, matching: find.text(hint)), findsOneWidget);
      expect(tester.widget<Switch>(control).value, isTrue);

      await tester.tap(control);
      await tester.pump();
      await settle(tester);
      expect(controller.settings.closingLabels, isFalse);
      expect(tester.widget<Switch>(control).value, isFalse);

      await tester.tap(control);
      await tester.pump();
      await settle(tester);
      expect(controller.settings.closingLabels, isTrue);
      await disposeTestApp(tester, dependencies);
    });
  }

  testWidgets('the switch for suggested messages', (tester) async {
    final controller = await pump(tester, const Locale('en'));
    final row = find.widgetWithText(SettingsRow, 'Suggest the next message');
    final control = find.descendant(of: row, matching: find.byType(Switch));
    expect(tester.widget<Switch>(control).value, isTrue);

    await tester.tap(control);
    await tester.pump();
    await settle(tester);
    expect(controller.settings.promptSuggestions, isFalse);
    expect(tester.widget<Switch>(control).value, isFalse);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the switch for keeping the Mac awake', (tester) async {
    final controller = await pump(tester, const Locale('en'));
    final row = find.widgetWithText(SettingsRow, 'Keep the Mac awake');
    final control = find.descendant(of: row, matching: find.byType(Switch));
    await tester.ensureVisible(control);
    await tester.tap(control);
    await tester.pump();
    await settle(tester);
    expect(controller.settings.keepAwake, isFalse);
    expect(tester.widget<Switch>(control).value, isFalse);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the switch for notifications', (tester) async {
    final controller = await pump(tester, const Locale('en'));
    final row = find.widgetWithText(SettingsRow, 'Notifications');
    final control = find.descendant(of: row, matching: find.byType(Switch));
    expect(tester.widget<Switch>(control).value, isTrue);

    await tester.tap(control);
    await tester.pump();
    await settle(tester);
    expect(controller.settings.notifications, isFalse);
    expect(tester.widget<Switch>(control).value, isFalse);
    await disposeTestApp(tester, dependencies);
  });
}
