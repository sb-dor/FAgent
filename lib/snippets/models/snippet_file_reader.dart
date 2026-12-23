import 'dart:convert';

import 'package:flutter_code_agent/snippets/models/snippet_template.dart';
import 'package:meta/meta.dart';

/// What is wrong with a snippet file.
enum SnippetFileProblem {
  /// A comma is missing at the end of the line.
  missingComma,

  /// The file ends before everything in it is closed.
  unexpectedEnd,

  /// Anything else that is not JSON.
  syntax,
}

/// {@template snippet_file_exception}
/// A snippet file that cannot be read, and where.
/// {@endtemplate}
@immutable
final class SnippetFileException implements Exception {
  /// {@macro snippet_file_exception}
  const SnippetFileException(this.line, this.problem);

  /// The line of the problem, from 1.
  final int line;

  /// What is wrong there.
  final SnippetFileProblem problem;

  @override
  String toString() => 'SnippetFileException: ${problem.name} in line $line';
}

/// The snippets in [text], a file in the format of VS Code's `dart.json`: JSON with comments and
/// trailing commas, one entry per snippet or per group of snippets.
///
/// A tab at the beginning of a body's line becomes two spaces, the indentation of Dart files.
///
/// Entries without a `prefix` or a `body` and those for other languages (`scope`) are left out.
/// Throws a [SnippetFileException] when [text] is not such a file.
List<SnippetTemplate> readSnippetFile(String text) {
  final json = _toPlainJson(text);
  final first = json.length - json.trimLeft().length;
  if (first == json.length) return const <SnippetTemplate>[];
  final Object? root;
  try {
    root = jsonDecode(json);
  } on FormatException catch (error) {
    throw _problemAt(json, error.offset ?? first, text);
  }
  if (root is! Map<String, Object?>) {
    throw SnippetFileException(_lineAt(json, first), SnippetFileProblem.syntax);
  }
  return <SnippetTemplate>[
    for (final MapEntry(key: name, :value) in root.entries)
      if (value is Map<String, Object?>)
        if (value.containsKey('body'))
          ?_template(name, value)
        else
          for (final MapEntry(key: name, :value) in value.entries)
            if (value is Map<String, Object?>) ?_template(name, value),
  ];
}

final RegExp _leadingTabs = RegExp(r'^\t+', multiLine: true);

SnippetTemplate? _template(String name, Map<String, Object?> json) {
  final prefixes = <String>[
    for (final prefix in _texts(json['prefix']))
      if (prefix.trim() case final prefix when prefix.isNotEmpty) prefix,
  ];
  final body = _texts(json['body'])
      .join('\n')
      .replaceAllMapped(_leadingTabs, (tabs) => '  ' * tabs[0]!.length);
  if (prefixes.isEmpty || body.isEmpty || !_isForDart(json['scope'])) return null;
  final description = _texts(json['description']).join(' ');
  return SnippetTemplate(
    prefixes: prefixes,
    description: description.isEmpty ? name : description,
    body: body,
  );
}

/// The texts of a value that is one text or a list of them.
List<String> _texts(Object? value) => switch (value) {
  final String text => <String>[text],
  final List<Object?> list => list.whereType<String>().toList(),
  _ => const <String>[],
};

/// Whether a snippet with [scope] (`flutter, dart`) is for Dart files; without one it is.
bool _isForDart(Object? scope) {
  if (scope is! String || scope.trim().isEmpty) return true;
  return scope
      .split(',')
      .map((language) => language.trim())
      .any(const {'dart', 'flutter'}.contains);
}

/// [text] with spaces in place of its comments and trailing commas, so that every offset and line
/// stays where it was.
String _toPlainJson(String text) {
  final units = List<int>.of(text.codeUnits);

  void blank(int start, int end) {
    for (var i = start; i < end; i++) {
      if (units[i] != _newline) units[i] = _space;
    }
  }

  // The last comma after a value, while only blanks follow it.
  int? comma;
  var afterValue = false;
  var i = 0;
  while (i < text.length) {
    switch (text[i]) {
      case '/' when text.startsWith('//', i):
        final end = text.indexOf('\n', i);
        final next = end < 0 ? text.length : end;
        blank(i, next);
        i = next;
      case '/' when text.startsWith('/*', i):
        final end = text.indexOf('*/', i + 2);
        if (end < 0) throw _unexpectedEnd(text);
        blank(i, end + 2);
        i = end + 2;
      case ' ' || '\t' || '\r' || '\n':
        i++;
      case ',':
        comma = afterValue ? i : null;
        afterValue = false;
        i++;
      case '}' || ']':
        if (comma != null) blank(comma, comma + 1);
        comma = null;
        afterValue = true;
        i++;
      case final character:
        comma = null;
        afterValue = !const {'{', '[', ':'}.contains(character);
        i = character == '"' ? _stringEnd(text, i) : i + 1;
    }
  }
  return String.fromCharCodes(units);
}

/// The problem `jsonDecode` met at [offset] of [json], the plain form of [text].
SnippetFileException _problemAt(String json, int offset, String text) {
  if (offset >= json.length) return _unexpectedEnd(text);
  if (_isCommaMissing(json, offset)) {
    final line = _lineAt(json, json.substring(0, offset).trimRight().length);
    return SnippetFileException(line, SnippetFileProblem.missingComma);
  }
  return SnippetFileException(_lineAt(json, offset), SnippetFileProblem.syntax);
}

SnippetFileException _unexpectedEnd(String text) =>
    SnippetFileException(_lineAt(text, text.trimRight().length), SnippetFileProblem.unexpectedEnd);

/// Whether [json], valid up to [offset], has a whole value there and the next one begins.
bool _isCommaMissing(String json, int offset) {
  if (!'"{[-0123456789tfn'.contains(json[offset])) return false;
  // For every open bracket, whether it is an object's.
  final objects = <bool>[];
  var afterValue = false;
  // Whether the next string is a name in an object.
  var atName = false;
  var i = 0;
  while (i < offset) {
    final character = json[i];
    i++;
    switch (character) {
      case ' ' || '\t' || '\r' || '\n':
        break;
      case '{' || '[':
        objects.add(character == '{');
        atName = objects.last;
        afterValue = false;
      case '}' || ']':
        objects.removeLast();
        afterValue = true;
      case ',':
        atName = objects.last;
        afterValue = false;
      case ':':
        atName = false;
      case '"':
        i = _stringEnd(json, i - 1);
        afterValue = !atName;
      default:
        afterValue = true;
    }
  }
  return afterValue && objects.isNotEmpty;
}

/// The offset after the string that begins at [start]: after its closing quote, or where its line
/// ends without one.
int _stringEnd(String text, int start) {
  var i = start + 1;
  while (i < text.length) {
    switch (text[i]) {
      case '"':
        return i + 1;
      case '\n':
        return i;
      case r'\':
        i += 2;
      default:
        i++;
    }
  }
  return text.length;
}

int _lineAt(String text, int offset) => '\n'.allMatches(text.substring(0, offset)).length + 1;

const int _newline = 0x0A;
const int _space = 0x20;
