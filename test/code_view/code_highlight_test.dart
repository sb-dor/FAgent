import 'package:flutter/painting.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/highlight/code_language.dart';
import 'package:flutter_code_agent/code_view/widgets/code_highlight.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every file gets the rules of its language', () {
    for (final path in <String>['a.dart', 'a.yaml', 'Podfile', 'a.toml', 'a.html', 'x']) {
      final theme = codeHighlightTheme(AppColors.light, path);

      expect(theme.languages.keys, <String>[codeLanguageOf(path)]);
    }
  });

  test('the theme uses only color tokens in light and dark', () {
    for (final colors in <AppColors>[AppColors.light, AppColors.dark]) {
      final allowed = <Color?>{
        null,
        colors.text,
        colors.muted,
        colors.ok,
        colors.danger,
        colors.syntaxKeyword,
        colors.syntaxControl,
        colors.syntaxType,
        colors.syntaxFunction,
        colors.syntaxVariable,
        colors.syntaxString,
        colors.syntaxNumber,
        colors.syntaxComment,
        colors.syntaxMeta,
      };
      final styles = codeHighlightTheme(colors, 'a.dart').theme;

      expect(styles['root']?.color, colors.text);
      expect(styles['keyword']?.color, colors.syntaxKeyword);
      expect(styles['string']?.color, colors.syntaxString);
      expect(styles['comment']?.color, colors.syntaxComment);
      expect(styles.values.map((style) => style.color), everyElement(isIn(allowed)));
    }
  });

  test('no scope of the theme has a dot, which the editor would cut off', () {
    expect(
      codeHighlightTheme(AppColors.dark, 'a.dart').theme.keys.where((key) => key.contains('.')),
      isEmpty,
    );
  });
}
