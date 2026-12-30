import 'package:flutter_code_agent/_core/highlight/bash_mode.dart';
import 'package:flutter_code_agent/_core/highlight/dart_mode.dart';
import 'package:path/path.dart' as p;
import 'package:re_highlight/languages/cpp.dart';
import 'package:re_highlight/languages/css.dart';
import 'package:re_highlight/languages/diff.dart';
import 'package:re_highlight/languages/gradle.dart';
import 'package:re_highlight/languages/groovy.dart';
import 'package:re_highlight/languages/ini.dart';
import 'package:re_highlight/languages/java.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/languages/kotlin.dart';
import 'package:re_highlight/languages/markdown.dart';
import 'package:re_highlight/languages/objectivec.dart';
import 'package:re_highlight/languages/plaintext.dart';
import 'package:re_highlight/languages/properties.dart';
import 'package:re_highlight/languages/python.dart';
import 'package:re_highlight/languages/ruby.dart';
import 'package:re_highlight/languages/sql.dart';
import 'package:re_highlight/languages/swift.dart';
import 'package:re_highlight/languages/typescript.dart';
import 'package:re_highlight/languages/xml.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/re_highlight.dart';

/// The scopes with a dot under names without one: the editor cuts a scope at its dot, and
/// `title.class` and `title.function` would look the same.
const Map<String, String> _scopeAliases = <String, String>{
  'title.class': 'type',
  'title.class.inherited': 'type',
  'title.function': 'title',
  'title.function.invoke': 'title',
  'function.dispatch': 'title',
  'variable.constant': 'variable',
  'variable.language': 'keyword',
  'meta.prompt': 'meta',
};

/// The highlight rules of each language name [codeLanguageOf] and [codeLanguageNamed] return.
final Map<String, Mode> codeModes = <String, Mode>{
  'dart': dartMode,
  'yaml': langYaml,
  'json': langJson,
  'swift': langSwift,
  'kotlin': langKotlin,
  'java': langJava,
  'gradle': langGradle,
  'groovy': langGroovy,
  'xml': langXml,
  'markdown': langMarkdown,
  'objectivec': langObjectivec,
  'cpp': langCpp,
  'bash': bashMode,
  'properties': langProperties,
  'ini': langIni,
  'css': langCss,
  'javascript': langJavascript,
  'typescript': langTypescript,
  'ruby': langRuby,
  'python': langPython,
  'sql': langSql,
  'diff': langDiff,
  'plaintext': langPlaintext,
}..forEach((_, mode) => mode.classNameAliases = _scopeAliases);

/// Language names by lower-case extension.
const Map<String, String> _byExtension = <String, String>{
  'dart': 'dart',
  'yaml': 'yaml',
  'yml': 'yaml',
  'json': 'json',
  'arb': 'json',
  'swift': 'swift',
  'kt': 'kotlin',
  'kts': 'kotlin',
  'java': 'java',
  'gradle': 'gradle',
  'groovy': 'groovy',
  'xml': 'xml',
  'plist': 'xml',
  'html': 'xml',
  'md': 'markdown',
  'm': 'objectivec',
  'mm': 'objectivec',
  'h': 'objectivec',
  'c': 'cpp',
  'cc': 'cpp',
  'cpp': 'cpp',
  'hpp': 'cpp',
  'sh': 'bash',
  'zsh': 'bash',
  'bash': 'bash',
  'properties': 'properties',
  'ini': 'ini',
  'toml': 'ini',
  'css': 'css',
  'js': 'javascript',
  'ts': 'typescript',
  'rb': 'ruby',
  'py': 'python',
  'sql': 'sql',
  'diff': 'diff',
  'patch': 'diff',
};

/// Language names of files known by their name alone.
const Map<String, String> _byName = <String, String>{'Podfile': 'ruby', 'Gemfile': 'ruby'};

/// What agents write after ``` besides the names and the extensions.
const Map<String, String> _byAlias = <String, String>{
  'shell': 'bash',
  'console': 'bash',
  'shellscript': 'bash',
  'jsonc': 'json',
  'json5': 'json',
  'jsx': 'javascript',
  'tsx': 'typescript',
  'objc': 'objectivec',
  'objective-c': 'objectivec',
  'c++': 'cpp',
  'svg': 'xml',
};

/// The highlight language of the file at [path]; `plaintext` for anything else.
String codeLanguageOf(String path) {
  final name = p.basename(path);
  return _byName[name] ??
      _byExtension[p.extension(name).replaceFirst('.', '').toLowerCase()] ??
      'plaintext';
}

/// The highlight language [name] of a fenced code block: a language, an extension or the path of a
/// file; `plaintext` for anything else.
String codeLanguageNamed(String? name) {
  if (name == null || name.isEmpty) return 'plaintext';
  final lower = name.toLowerCase();
  if (codeModes.containsKey(lower)) return lower;
  return _byAlias[lower] ?? _byExtension[lower] ?? codeLanguageOf(name);
}
