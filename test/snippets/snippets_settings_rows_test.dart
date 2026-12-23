import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/app_settings/widgets/app_settings_config_widget.dart';
import 'package:flutter_code_agent/app_settings/widgets/settings_row.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/snippets/models/snippet_file_reader.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:flutter_code_agent/snippets/widgets/snippets_config_widget.dart';
import 'package:flutter_code_agent/snippets/widgets/snippets_settings_rows.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_snippets_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late MemorySnippetsRepository repository;
  late Dependencies dependencies;

  setUp(() => repository = MemorySnippetsRepository());

  Future<void> pumpRows(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    bool dark = false,
  }) async {
    useDesktopView(tester);
    dependencies = testDependencies(snippetsRepository: repository);
    await tester.pumpWidget(
      testApp(
        const SnippetsConfigWidget(
          child: SettingsCard(children: <Widget>[BuiltinSnippetsRow(), UserSnippetsRow()]),
        ),
        dependencies: dependencies,
        withSettings: true,
        locale: locale,
        theme: dark ? AppTheme.dark() : AppTheme.light(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> fileIs(WidgetTester tester, UserSnippets file) async {
    repository.library.value = SnippetLibrary(file: file);
    await tester.pump();
  }

  testWidgets('the switch turns the built-in snippets off and on', (tester) async {
    await pumpRows(tester);
    final settings = AppSettingsConfigInhWidget.of(tester.element(find.byType(BuiltinSnippetsRow)))
        .controller;
    expect(find.text('Flutter snippets'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

    for (final on in <bool>[false, true]) {
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(settings.settings.flutterSnippets, on);
      expect(tester.widget<Switch>(find.byType(Switch)).value, on);
    }
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('loads the snippets by itself and shows no state before', (tester) async {
    final loading = repository.loading = Completer<void>();
    await pumpRows(tester);
    expect(repository.loads, 1);
    expect(find.text('My snippets'), findsOneWidget);
    expect(find.text('None yet'), findsNothing);
    final height = tester.getSize(find.byType(UserSnippetsRow)).height;

    loading.complete();
    await tester.pumpAndSettle();
    expect(find.text('None yet'), findsOneWidget);
    expect(tester.getSize(find.byType(UserSnippetsRow)).height, height);
    await disposeTestApp(tester, dependencies);
  });

  const problems = <(UserSnippets, String, String)>[
    (UserSnippets$Missing(), 'None yet', 'Пока нет'),
    (UserSnippets$Loaded(0), 'None yet', 'Пока нет'),
    (UserSnippets$Loaded(1), '1 snippet', '1 сниппет'),
    (UserSnippets$Loaded(3), '3 snippets', '3 сниппета'),
    (UserSnippets$Loaded(12), '12 snippets', '12 сниппетов'),
    (UserSnippets$Loaded(21), '21 snippets', '21 сниппет'),
    (
      UserSnippets$Broken(14, SnippetFileProblem.missingComma),
      'Line 14: a comma is missing',
      'Строка 14: не хватает запятой',
    ),
    (
      UserSnippets$Broken(20, SnippetFileProblem.unexpectedEnd),
      'Line 20: the file ends too early',
      'Строка 20: файл обрывается раньше времени',
    ),
    (
      UserSnippets$Broken(3, SnippetFileProblem.syntax),
      'Line 3: this is not valid JSON',
      'Строка 3: это неверный JSON',
    ),
    (UserSnippets$Unreadable(), 'The file cannot be read', 'Файл не читается'),
  ];
  for (final russian in <bool>[false, true]) {
    testWidgets('a change of the file shows at once, ${russian ? 'ru' : 'en'}', (tester) async {
      await pumpRows(tester, locale: Locale(russian ? 'ru' : 'en'), dark: russian);
      final colors = tester.element(find.byType(UserSnippetsRow)).colors;
      for (final (file, english, inRussian) in problems) {
        await fileIs(tester, file);
        final state = find.text(russian ? inRussian : english);
        expect(state, findsOneWidget, reason: '$file');
        expect(
          tester.widget<Text>(state).style!.color,
          file is UserSnippets$Broken || file is UserSnippets$Unreadable
              ? colors.danger
              : colors.muted,
          reason: '$file',
        );
      }
      await disposeTestApp(tester, dependencies);
    });
  }

  testWidgets('Open opens the file; a failure shows until the next attempt', (tester) async {
    await pumpRows(tester);
    final open = find.widgetWithText(CompactButton, 'Open');

    repository.openError = const ProcessException('open', <String>['-t'], 'no app for it', 1);
    await tester.tap(open);
    await tester.pumpAndSettle();
    final error = find.text('open failed: no app for it');
    expect(repository.opened, 1);
    expect(error, findsOneWidget);
    expect(
      tester.widget<Text>(error).style!.color,
      tester.element(find.byType(UserSnippetsRow)).colors.danger,
    );

    repository.openError = const FileSystemException(
      'Creation failed',
      '/support/snippets/dart.json',
    );
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('/support/snippets/dart.json: Creation failed'), findsOneWidget);

    repository.openError = null;
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(repository.opened, 3);
    expect(find.text('None yet'), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });
}
