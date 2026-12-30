import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/highlight/code_language.dart';
import 'package:flutter_code_agent/_core/highlight/code_theme.dart';
import 'package:re_editor/re_editor.dart';

/// The highlighting of the file at [path] in the colors of [colors].
CodeHighlightTheme codeHighlightTheme(AppColors colors, String path) {
  final language = codeLanguageOf(path);
  return CodeHighlightTheme(
    languages: <String, CodeHighlightThemeMode>{
      language: CodeHighlightThemeMode(mode: codeModes[language]!),
    },
    theme: codeThemeStyles(colors, language: language),
  );
}
