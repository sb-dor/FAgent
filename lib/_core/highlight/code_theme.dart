import 'package:flutter/painting.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';

/// The highlight classes in the syntax colors of [colors], as VS Code colors them (Dark+ and
/// Light+). A few classes mean another thing in some languages, so the [language] is needed.
Map<String, TextStyle> codeThemeStyles(AppColors colors, {required String language}) {
  TextStyle style(Color color) => TextStyle(color: color);
  final text = style(colors.text);
  final keyword = style(colors.syntaxKeyword);
  final type = style(colors.syntaxType);
  final function = style(colors.syntaxFunction);
  final variable = style(colors.syntaxVariable);
  final string = style(colors.syntaxString);
  final comment = style(colors.syntaxComment);
  return <String, TextStyle>{
    'root': text,
    'keyword': keyword,
    'control': style(colors.syntaxControl),
    'literal': keyword,
    // Commands of the shell; types and functions of the language elsewhere.
    'built_in': language == 'bash' ? function : type,
    'type': type,
    'class': text,
    'class-title': type,
    'function': text,
    'title': function,
    'params': variable,
    'variable': variable,
    'template-variable': variable,
    'property': variable,
    // VS Code colors the keys of YAML as tags.
    'attr': language == 'yaml' ? keyword : variable,
    'attribute': variable,
    'name': keyword,
    'tag': style(colors.muted),
    'selector-tag': function,
    'selector-id': function,
    'selector-class': function,
    'selector-attr': function,
    'selector-pseudo': function,
    'string': string,
    'regexp': string,
    'code': string,
    'link': string,
    'subst': text,
    'symbol': style(colors.syntaxNumber),
    'number': style(colors.syntaxNumber),
    'comment': comment,
    'quote': comment,
    'doctag': keyword,
    'meta': style(colors.syntaxMeta),
    'section': keyword,
    'bullet': keyword,
    'strong': const TextStyle(fontWeight: FontWeight.bold),
    'emphasis': const TextStyle(fontStyle: FontStyle.italic),
    'addition': style(colors.ok),
    'deletion': style(colors.danger),
  };
}

/// The style of [scope] in [styles]: of the whole scope, or of its innermost part that has one.
/// The same way the editor looks it up, so code looks the same everywhere.
TextStyle? codeStyleOf(Map<String, TextStyle> styles, String? scope) {
  var rest = scope;
  while (rest != null) {
    if (styles[rest] case final style?) return style;
    final dash = rest.indexOf('-');
    rest = dash < 0 ? null : rest.substring(dash + 1);
  }
  return null;
}
