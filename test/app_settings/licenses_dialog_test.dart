import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/app_settings/widgets/licenses_dialog.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/snippets/data/snippet_licenses.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

/// Counts what is read from the real assets.
class _Bundle extends CachingAssetBundle {
  final List<String> loaded = <String>[];

  @override
  Future<ByteData> load(String key) {
    loaded.add(key);
    return rootBundle.load(key);
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  TestWidgetsFlutterBinding.ensureInitialized();
  final bundle = _Bundle();
  // Twice, as when the initialization runs again after a failure.
  registerSnippetLicenses(bundle: bundle);
  registerSnippetLicenses(bundle: bundle);
  final loadedAtRegistration = bundle.loaded.length;

  test('the notices are registered once and read only when they are asked for', () async {
    expect(loadedAtRegistration, 0);
    final entries = await LicenseRegistry.licenses.toList();
    final texts = <String, String>{
      for (final entry in entries)
        entry.packages.single: entry.paragraphs.map((paragraph) => paragraph.text).join('\n'),
    };
    expect(entries, hasLength(2));
    expect(texts.keys, <String>['Flutter Snippets', 'Flutter Plus']);
    // The licence asks for the whole notice, unchanged; only its line breaks may differ.
    String words(String text) => text.trim().split(RegExp(r'\s+')).join(' ');
    for (final (collection, asset, owner) in const <(String, String, String)>[
      ('Flutter Snippets', 'LICENSE-flutter-snippets.txt', 'Copyright (c) 2018 alexisvt'),
      ('Flutter Plus', 'LICENSE-flutter-plus.txt', 'Copyright (c) 2024 Plague Fox'),
    ]) {
      final notice = await rootBundle.loadString('assets/snippets/$asset');
      expect(notice, contains(owner));
      expect(words(texts[collection]!), words(notice));
    }
  });

  late Dependencies dependencies;

  /// Opens Settings → General and the licences from there.
  Future<void> openLicenses(
    WidgetTester tester, {
    Size size = const Size(900, 600),
    Locale locale = const Locale('en'),
    bool dark = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    dependencies = testDependencies();
    await tester.pumpWidget(
      testApp(
        const WorkspaceConfigWidget(),
        dependencies: dependencies,
        withSettings: true,
        locale: locale,
        theme: dark ? AppTheme.dark() : AppTheme.light(),
      ),
    );
    await tester.pumpAndSettle();
    WorkspaceConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget))).dataController
        .openView(WorkspaceView.settings, section: 'general');
    await tester.pumpAndSettle();
    final open = find.widgetWithText(
      CompactButton,
      locale.languageCode == 'ru' ? 'Открыть' : 'Open',
    );
    await tester.ensureVisible(open.last);
    await tester.pumpAndSettle();
    await tester.tap(open.last);
    await tester.pumpAndSettle();
  }

  bool settingsAreOpen(WidgetTester tester) =>
      find.byKey(const ValueKey<String>('page-content')).evaluate().isNotEmpty;

  for (final size in const <Size>[Size(900, 600), Size(1600, 1000)]) {
    for (final locale in const <Locale>[Locale('en'), Locale('ru')]) {
      for (final dark in const <bool>[false, true]) {
        testWidgets('shows both notices at ${size.width.toInt()}×${size.height.toInt()}, '
            '${locale.languageCode}, ${dark ? 'dark' : 'light'}', (tester) async {
          await openLicenses(tester, size: size, locale: locale, dark: dark);
          final dialog = find.byType(LicensesDialog);
          final colors = tester.element(dialog).colors;
          expect(find.text(locale.languageCode == 'ru' ? 'Лицензии' : 'Licenses'), findsOneWidget);
          expect(find.descendant(of: dialog, matching: find.text('Flarness')), findsOneWidget);
          expect(find.text('Flutter Snippets'), findsOneWidget);
          expect(find.text('Flutter Plus'), findsOneWidget);
          // Below the window buttons, whatever the height of the window.
          expect(tester.getTopLeft(find.byType(LicensePage)).dy, greaterThanOrEqualTo(24));

          await tester.tap(find.text('Flutter Plus'));
          await tester.pumpAndSettle();
          final notice = find.textContaining('Permission is hereby granted');
          expect(notice, findsOneWidget);
          // The page covers the dialog with the background of the app.
          expect(
            tester
                .widgetList<Material>(
                  find.descendant(
                    of: find.byType(LicensePage),
                    matching: find.ancestor(of: notice, matching: find.byType(Material)),
                  ),
                )
                .where((material) => material.type != MaterialType.transparency)
                .map((material) => material.color)
                .toSet(),
            <Color>{colors.bg},
          );
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: notice, matching: find.byType(RichText)),
          );
          expect(paragraph.text.style!.color, colors.text);
          expect(tester.takeException(), isNull);
          await disposeTestApp(tester, dependencies);
        });
      }
    }
  }

  testWidgets('Esc closes the dialog, from the list and from a notice', (tester) async {
    await openLicenses(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(LicensesDialog), findsNothing);
    expect(settingsAreOpen(tester), isTrue);

    await tester.tap(find.widgetWithText(CompactButton, 'Open').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flutter Snippets'));
    await tester.pumpAndSettle();
    expect(find.textContaining('alexisvt'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(LicensesDialog), findsNothing);
    expect(settingsAreOpen(tester), isTrue);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the back buttons go from a notice to the list and from the list to Settings', (
    tester,
  ) async {
    await openLicenses(tester);
    await tester.tap(find.text('Flutter Snippets'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    expect(find.text('Flutter Plus'), findsOneWidget);
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    expect(find.byType(LicensesDialog), findsNothing);
    expect(settingsAreOpen(tester), isTrue);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('Esc closes the dialog after the way back from a notice', (tester) async {
    await openLicenses(tester);
    await tester.tap(find.text('Flutter Snippets'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(LicensesDialog), findsNothing);
    await disposeTestApp(tester, dependencies);
  });
}
