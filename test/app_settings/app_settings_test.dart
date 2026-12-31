import 'package:drift/drift.dart' hide isNull;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/app_close/widgets/app_close_guard.dart';
import 'package:flutter_code_agent/app_settings/data/app_settings_repository.dart';
import 'package:flutter_code_agent/app_settings/models/app_settings.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/initialization/widget/app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('missing or broken settings fall back to defaults', () {
    for (final json in const <Object?>[
      null,
      'oops',
      <String, Object?>{'themeMode': 'neon', 'rightPaneWidth': 9000},
    ]) {
      final settings = AppSettings.fromJson(json);
      expect(settings.themeMode, ThemeMode.system);
      expect(settings.locale, isNull);
      expect(settings.sidebarVisible, isTrue);
      expect(settings.defaultAgentId, 'claude');
    }
    expect(
      AppSettings.fromJson(const <String, Object?>{'rightPaneWidth': 9000}).rightPaneWidth,
      560,
    );
    expect(AppSettings.fromJson(const <String, Object?>{'rightPaneWidth': 10}).rightPaneWidth, 340);
    expect(AppSettings.fromJson(const <String, Object?>{'locale': 'xx'}).locale, isNull);
  });

  test('chatPaneWidth defaults to 420, is read tolerantly and round-trips', () {
    double read(Object? value) =>
        AppSettings.fromJson(<String, Object?>{'chatPaneWidth': value}).chatPaneWidth;
    expect(const AppSettings().chatPaneWidth, 420);
    expect(read(10), 320);
    expect(read(900), 900);
    expect(read('x'), 420);
    expect(read(double.nan), 420);
    expect(read(double.infinity), 420);

    final changed = const AppSettings().copyWith(chatPaneWidth: 500);
    expect(AppSettings.fromJson(changed.toJson()), changed);
    expect(changed.copyWith(themeMode: ThemeMode.dark).chatPaneWidth, 500);
    expect(changed, isNot(const AppSettings()));
    expect(changed.hashCode, isNot(const AppSettings().hashCode));
  });

  test('reloadAfterTurn round-trips and defaults to false', () {
    expect(const AppSettings().reloadAfterTurn, isFalse);
    expect(AppSettings.fromJson(null).reloadAfterTurn, isFalse);
    expect(
      AppSettings.fromJson(const <String, Object?>{'reloadAfterTurn': 'yes'}).reloadAfterTurn,
      isFalse,
    );
    final enabled = const AppSettings().copyWith(reloadAfterTurn: true);
    expect(enabled.toJson()['reloadAfterTurn'], isTrue);
    expect(AppSettings.fromJson(enabled.toJson()), enabled);
    expect(enabled, isNot(const AppSettings()));
    expect(enabled.hashCode, isNot(const AppSettings().hashCode));
  });

  test('new fields default and round trip', () {
    const defaults = AppSettings();
    expect(defaults.askBeforeQuit, isTrue);
    expect(defaults.feedDensity, FeedDensity.comfortable);
    expect(defaults.feedView, FeedView.normal);
    expect(defaults.projectOrg, 'com.example');
    expect(defaults.projectTemplate, NewProjectTemplate.architecture);
    expect(defaults.devToolsTarget, DevToolsTarget.browser);

    final changed = defaults.copyWith(
      askBeforeQuit: false,
      feedDensity: FeedDensity.compact,
      feedView: FeedView.answers,
      projectOrg: 'dev.avaz',
      projectTemplate: NewProjectTemplate.plain,
      devToolsTarget: DevToolsTarget.app,
    );
    expect(AppSettings.fromJson(changed.toJson()), changed);
    expect(changed, isNot(defaults));
    expect(changed.hashCode, isNot(defaults.hashCode));
    expect(AppSettings.fromJson(changed.toJson()).askBeforeQuit, isFalse);
  });

  test('bad stored values fall back', () {
    final settings = AppSettings.fromJson(const <String, Object?>{
      'feedDensity': 'huge',
      'feedView': 'nothing',
      'projectOrg': 'Com.Example',
      'projectTemplate': 1,
      'askBeforeQuit': 'no',
      'devToolsTarget': 'moon',
    });
    expect(settings, const AppSettings());
  });

  test('session defaults round-trip and never keep bypass', () {
    final settings = AppSettings.fromJson(const <String, Object?>{
      'sessionDefaults': <String, Object?>{
        'claude': <String, Object?>{'model': 'sonnet', 'mode': 'bypassPermissions', 'n': 3},
        'x': 5,
      },
    });
    expect(settings.sessionDefaults, <String, Map<String, String>>{
      'claude': <String, String>{'model': 'sonnet'},
    });
    expect(AppSettings.fromJson(settings.toJson()), settings);
    expect(
      settings
          .copyWith(
            sessionDefaults: const <String, Map<String, String>>{
              'claude': <String, String>{'mode': 'bypassPermissions', 'model': 'opus'},
            },
          )
          .sessionDefaults,
      <String, Map<String, String>>{
        'claude': <String, String>{'model': 'opus'},
      },
    );
    expect(const AppSettings().sessionDefaults, isEmpty);
    expect(settings == const AppSettings(), isFalse);
  });

  test('wrong-typed fields fall back to their defaults', () {
    final settings = AppSettings.fromJson(const <String, Object?>{
      'themeMode': 3,
      'locale': 7,
      'sidebarVisible': 'yes',
      'rightPaneVisible': 'x',
      'rightPaneWidth': '400',
      'defaultAgentId': 5,
    });
    expect(settings, const AppSettings());
    expect(
      AppSettings.fromJson(const <String, Object?>{'defaultAgentId': ''}).defaultAgentId,
      'claude',
    );
  });

  test('a non-finite pane width falls back to the default', () {
    for (final width in <double>[double.nan, double.infinity, double.negativeInfinity]) {
      expect(
        AppSettings.fromJson(<String, Object?>{'rightPaneWidth': width}).rightPaneWidth,
        AppSettings.defaultRightPaneWidth,
      );
    }
  });

  test('"by window width" survives a JSON round trip', () {
    const settings = AppSettings(sidebarVisible: false);
    expect(settings.rightPaneVisible, isNull);
    expect(AppSettings.fromJson(settings.toJson()).rightPaneVisible, isNull);
    expect(AppSettings.fromJson(settings.toJson()), settings);
  });

  test('copyWith keeps unset fields and resets nullable ones on request', () {
    const settings = AppSettings(locale: Locale('ru'), rightPaneVisible: true, rightPaneWidth: 400);
    expect(settings.copyWith(themeMode: ThemeMode.dark).locale, const Locale('ru'));
    expect(settings.copyWith(themeMode: ThemeMode.dark).rightPaneVisible, isTrue);
    expect(settings.copyWith(resetLocale: true).locale, isNull);
    expect(settings.copyWith(resetRightPaneVisible: true).rightPaneVisible, isNull);
    expect(settings.copyWith(resetLocale: true).rightPaneWidth, 400);
    expect(settings.copyWith(locale: const Locale('en'), resetLocale: true).locale, isNull);
  });

  test('settings round-trip through JSON', () {
    const settings = AppSettings(
      themeMode: ThemeMode.dark,
      locale: Locale('ru'),
      sidebarVisible: false,
      rightPaneVisible: true,
      rightPaneWidth: 420,
    );
    expect(AppSettings.fromJson(settings.toJson()), settings);
    expect(AppSettings.fromJson(settings.toJson()).hashCode, settings.hashCode);
  });

  group('repository', () {
    late Dependencies dependencies;
    late AppSettingsRepositoryImpl repository;

    setUp(() {
      dependencies = testDependencies();
      repository = AppSettingsRepositoryImpl(database: dependencies.database);
    });
    tearDown(() => dependencies.database.close());

    test('stores one row and emits updates', () async {
      expect(await repository.watch().first, const AppSettings());

      await repository.update(const AppSettings(themeMode: ThemeMode.dark));
      await repository.update(const AppSettings(themeMode: ThemeMode.dark, rightPaneWidth: 400));

      expect((await repository.watch().first).themeMode, ThemeMode.dark);
      expect((await repository.watch().first).rightPaneWidth, 400);
      final rows = await dependencies.database.select(dependencies.database.appSettingsTable).get();
      expect(rows, hasLength(1));
    });

    test('a live watch() stream emits after update', () async {
      final emitted = <AppSettings>[];
      final subscription = repository.watch().listen(emitted.add);
      addTearDown(subscription.cancel);
      await pumpEventQueue();
      expect(emitted, <AppSettings>[const AppSettings()]);

      await repository.update(const AppSettings(themeMode: ThemeMode.dark));
      await pumpEventQueue();
      await repository.update(const AppSettings(themeMode: ThemeMode.dark, sidebarVisible: false));
      await pumpEventQueue();

      expect(emitted.map((s) => s.themeMode), <ThemeMode>[
        ThemeMode.system,
        ThemeMode.dark,
        ThemeMode.dark,
      ]);
      expect(emitted.last.sidebarVisible, isFalse);
    });

    test('a row with invalid JSON reads as defaults', () async {
      await dependencies.database
          .into(dependencies.database.appSettingsTable)
          .insert(AppSettingsTableCompanion.insert(key: 'app', value: '{'));
      expect(await repository.watch().first, const AppSettings());
    });
  });

  group('the real App', () {
    setUp(() {
      // window_manager is used by AppCloseGuard; the platform side does not exist in tests.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('window_manager'),
        (call) async => null,
      );
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('window_manager'), null),
    );

    Future<void> pumpApp(WidgetTester tester, Dependencies dependencies) async {
      useDesktopView(tester);
      await tester.pumpWidget(
        dependencies.inject(child: const AppSettingsConfigWidget(child: App())),
      );
      await tester.pumpAndSettle();
    }

    BuildContext appContext(WidgetTester tester) => tester.element(find.byType(AppCloseGuard));

    testWidgets('dark mode applies once the change is stored', (tester) async {
      final dependencies = testDependencies();
      await pumpApp(tester, dependencies);
      expect(Theme.of(appContext(tester)).brightness, Brightness.light);
      expect(find.text('Skills'), findsOneWidget);

      AppSettingsConfigInhWidget.of(appContext(tester)).controller
          .update((current) => current.copyWith(themeMode: ThemeMode.dark));
      await tester.pumpAndSettle();
      expect(Theme.of(appContext(tester)).brightness, Brightness.dark);

      final stored = await tester.runAsync(
        () => AppSettingsRepositoryImpl(database: dependencies.database).watch().first,
      );
      expect(stored!.themeMode, ThemeMode.dark);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('stored dark theme and Russian language apply on start', (tester) async {
      final dependencies = testDependencies();
      await tester.runAsync(
        () =>
            AppSettingsRepositoryImpl(database: dependencies.database)
                .update(const AppSettings(themeMode: ThemeMode.dark, locale: Locale('ru'))),
      );
      await pumpApp(tester, dependencies);

      expect(Theme.of(appContext(tester)).brightness, Brightness.dark);
      expect(find.text('Скиллы'), findsOneWidget);
      expect(find.text('Skills'), findsNothing);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('a panel setting rebuilds neither the app nor its theme', (tester) async {
      final dependencies = testDependencies();
      await pumpApp(tester, dependencies);
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      final theme = Theme.of(appContext(tester));
      final controller = AppSettingsConfigInhWidget.of(appContext(tester)).controller
        ..update((current) => current.copyWith(sidebarVisible: false))
        ..update((current) => current.copyWith(rightPaneWidth: 500));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(controller.settings.sidebarVisible, isFalse);

      expect(identical(tester.widget<MaterialApp>(find.byType(MaterialApp)), app), isTrue);
      expect(identical(Theme.of(appContext(tester)), theme), isTrue);
      await disposeTestApp(tester, dependencies);
    });

    testWidgets('switching the language applies at once', (tester) async {
      final dependencies = testDependencies();
      await pumpApp(tester, dependencies);
      AppSettingsConfigInhWidget.of(appContext(tester)).controller
          .update((current) => current.copyWith(locale: const Locale('ru')));
      await tester.pumpAndSettle();
      expect(find.text('Скиллы'), findsOneWidget);
      await disposeTestApp(tester, dependencies);
    });
  });

  test('formatOnSave defaults to true, round-trips, and a non-bool is true', () {
    expect(const AppSettings().formatOnSave, isTrue);
    final off = const AppSettings().copyWith(formatOnSave: false);
    expect(AppSettings.fromJson(off.toJson()).formatOnSave, isFalse);
    expect(
      AppSettings.fromJson(const <String, Object?>{'formatOnSave': 'no'}).formatOnSave,
      isTrue,
    );
    expect(off, isNot(const AppSettings()));
  });

  test('notifications defaults to true, round-trips, and a non-bool is true', () {
    expect(const AppSettings().notifications, isTrue);
    final off = const AppSettings().copyWith(notifications: false);
    expect(off.copyWith().notifications, isFalse);
    expect(AppSettings.fromJson(off.toJson()).notifications, isFalse);
    expect(AppSettings.fromJson(const <String, Object?>{'notifications': 1}).notifications, isTrue);
    expect(off, isNot(const AppSettings()));
    expect(off.hashCode, isNot(const AppSettings().hashCode));
  });

  test('zoom goes in tenths between its ends and is kept', () {
    expect(const AppSettings().zoom, 1);
    var settings = const AppSettings();
    final up = <double>[
      for (var i = 0; i < 6; i++) (settings = settings.copyWith(zoom: settings.zoomBy(1))).zoom,
    ];
    expect(up, <double>[1.1, 1.2, 1.3, 1.4, 1.5, 1.5]);
    expect(settings, isNot(const AppSettings()));
    expect(AppSettings.fromJson(settings.toJson()).zoom, 1.5);
    expect(settings.copyWith(zoom: 0.8).zoomBy(-1), 0.8);
    for (final (stored, zoom) in <(Object?, double)>[
      (9, 1.5),
      (0, 0.8),
      ('x', 1),
      (double.nan, 1),
    ]) {
      expect(AppSettings.fromJson(<String, Object?>{'zoom': stored}).zoom, zoom);
    }
  });

  test('zoom goes no further than the window has room for', () {
    final large = const AppSettings().copyWith(zoom: 1.5);
    // It is kept for a larger window.
    expect(large.zoomBy(1, limit: 1.33), 1.5);
    expect(large.zoomBy(1, limit: 1), 1.5);
    // From what is seen, not from what is stored.
    expect(large.zoomBy(-1, limit: 1.33), 1.2);
    expect(const AppSettings().zoomBy(1, limit: 1.1), 1.1);
    expect(const AppSettings().zoomBy(1, limit: 1), 1);
    expect(const AppSettings().zoomBy(-1, limit: 1), 0.9);
  });

  test('keepAwake defaults to true, round-trips, and a non-bool is true', () {
    expect(const AppSettings().keepAwake, isTrue);
    final off = const AppSettings().copyWith(keepAwake: false);
    expect(off, isNot(const AppSettings()));
    expect(off.copyWith().keepAwake, isFalse);
    expect(AppSettings.fromJson(off.toJson()).keepAwake, isFalse);
    expect(AppSettings.fromJson(const <String, Object?>{'keepAwake': 1}).keepAwake, isTrue);
  });

  test('promptSuggestions defaults to true, round-trips, and a non-bool is true', () {
    expect(const AppSettings().promptSuggestions, isTrue);
    final off = const AppSettings().copyWith(promptSuggestions: false);
    expect(off.copyWith().promptSuggestions, isFalse);
    expect(AppSettings.fromJson(off.toJson()).promptSuggestions, isFalse);
    expect(
      AppSettings.fromJson(const <String, Object?>{'promptSuggestions': 1}).promptSuggestions,
      isTrue,
    );
    expect(off, isNot(const AppSettings()));
    expect(off.hashCode, isNot(const AppSettings().hashCode));
  });

  test('closingLabels defaults to true, round-trips, and a non-bool is true', () {
    expect(const AppSettings().closingLabels, isTrue);
    final off = const AppSettings().copyWith(closingLabels: false);
    expect(off.copyWith().closingLabels, isFalse);
    expect(AppSettings.fromJson(off.toJson()).closingLabels, isFalse);
    expect(AppSettings.fromJson(const <String, Object?>{}).closingLabels, isTrue);
    expect(
      AppSettings.fromJson(const <String, Object?>{'closingLabels': 'no'}).closingLabels,
      isTrue,
    );
    expect(off, isNot(const AppSettings()));
    expect(off.hashCode, isNot(const AppSettings().hashCode));
  });

  test('flutterSnippets defaults to true, round-trips, and a non-bool is true', () {
    expect(const AppSettings().flutterSnippets, isTrue);
    final off = const AppSettings().copyWith(flutterSnippets: false);
    expect(off.copyWith().flutterSnippets, isFalse);
    expect(AppSettings.fromJson(off.toJson()).flutterSnippets, isFalse);
    expect(
      AppSettings.fromJson(const <String, Object?>{'flutterSnippets': 'no'}).flutterSnippets,
      isTrue,
    );
    expect(off, isNot(const AppSettings()));
    expect(off.hashCode, isNot(const AppSettings().hashCode));
  });

  test('crashReports defaults to false and crashReportsSince round-trips in UTC', () {
    expect(const AppSettings().crashReports, isFalse);
    expect(const AppSettings().crashReportsSince, isNull);
    final since = DateTime.utc(2026, 11, 22, 10, 30);
    final on = const AppSettings().copyWith(crashReports: true, crashReportsSince: since);
    final restored = AppSettings.fromJson(on.toJson());
    expect(restored.crashReports, isTrue);
    expect(restored.crashReportsSince, since);
    expect(on.toJson()['crashReportsSince'], '2026-11-22T10:30:00.000Z');
    expect(on, isNot(const AppSettings()));
  });

  test('an unreadable crashReportsSince becomes null and a non-bool switch is off', () {
    for (final value in const <Object?>['yesterday', 42, true]) {
      expect(
        AppSettings.fromJson(<String, Object?>{'crashReportsSince': value}).crashReportsSince,
        isNull,
      );
    }
    expect(
      AppSettings.fromJson(const <String, Object?>{'crashReports': 'yes'}).crashReports,
      isFalse,
    );
  });
}
