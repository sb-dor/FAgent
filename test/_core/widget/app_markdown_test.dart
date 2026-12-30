import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/widget/app_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/span_color.dart';

void main() {
  Future<void> pump(WidgetTester tester, String data, {bool selectable = true, ThemeData? theme}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: theme ?? AppTheme.dark(),
          home: Scaffold(
            body: AppMarkdown(data: data, selectable: selectable),
          ),
        ),
      );

  for (final selectable in <bool>[true, false]) {
    testWidgets('a fenced block is colored by its language, selectable: $selectable', (
      tester,
    ) async {
      await pump(tester, 'Look:\n\n```dart\nfinal a = load(1);\n```\n', selectable: selectable);

      expect(spanColorOf(tester, 'final'), AppColors.dark.syntaxKeyword);
      expect(spanColorOf(tester, 'load'), AppColors.dark.syntaxFunction);
      expect(spanColorOf(tester, '1'), AppColors.dark.syntaxNumber);
      expect(spanColorOf(tester, 'Look:'), AppColors.dark.text);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a block without a language is plain, in the code font', (tester) async {
    await pump(tester, '```\nfinal a = 1;\n```');

    expect(spanColorOf(tester, 'final a = 1;'), AppColors.dark.text);
    final text = tester.widget<EditableText>(find.byType(EditableText));
    expect(text.style.fontFamily, AppText.monoFamily);
    // Without the line break before the closing fence.
    expect(text.controller.text, 'final a = 1;');
  });

  testWidgets('a block that grows and a new theme are colored again', (tester) async {
    await pump(tester, '```dart\nfinal a');
    expect(spanColorOf(tester, 'a'), AppColors.dark.syntaxVariable);

    await pump(tester, '```dart\nfinal a = load();\n```');
    expect(spanColorOf(tester, 'load'), AppColors.dark.syntaxFunction);

    await pump(tester, '```dart\nfinal a = load();\n```', theme: AppTheme.light());
    await tester.pumpAndSettle();
    expect(spanColorOf(tester, 'load'), AppColors.light.syntaxFunction);
  });

  testWidgets('blocks of different languages do not mix, inline code stays text', (tester) async {
    await pump(tester, '```yaml\nname: x\n```\n\nand `final` too\n\n```dart\nfinal b;\n```');

    expect(spanColorOf(tester, 'name:'), AppColors.dark.syntaxKeyword);
    expect(spanColorOf(tester, 'b'), AppColors.dark.syntaxVariable);
    expect(find.textContaining('final', findRichText: true), findsWidgets);
  });
}
