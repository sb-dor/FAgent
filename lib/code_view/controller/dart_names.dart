import 'dart:math' as math;

import 'package:flutter_code_agent/_core/dart_analysis/models/lsp_range.dart';

/// Words that are never a name.
const Set<String> _reserved = <String>{
  'assert', 'break', 'case', 'catch', 'class', 'const', 'continue', 'default', 'do', 'else', //
  'enum', 'extends', 'false', 'final', 'finally', 'for', 'if', 'in', 'is', 'new', 'null',
  'rethrow', 'return', 'super', 'switch', 'this', 'throw', 'true', 'try', 'var', 'void', 'while',
  'with',
};

/// Words that are names only right after a `.`: what follows them does not tell.
const Set<String> _afterDot = <String>{
  'Function', 'async', 'await', 'dynamic', 'operator', 'sync', 'yield', //
};

/// Words that are keywords unless a `(` comes right after them, or one of [_followsName].
const Set<String> _contextual = <String>{
  'abstract', 'as', 'augment', 'base', 'covariant', 'deferred', 'export', 'extension', //
  'external', 'factory', 'get', 'hide', 'implements', 'import', 'interface', 'late', 'library',
  'mixin', 'native', 'of', 'on', 'part', 'required', 'sealed', 'set', 'show', 'static', 'typedef',
  'when',
};

/// What comes after a name, and hardly ever after a [_contextual] keyword.
const String _followsName = '.,;)]}:?!+-*/%&|=<>[';

/// Whether the name at [position] of the Dart [text], which begins there, is that of a parameter in
/// `{super.name}` of a constructor; also at its `super`. A member in a map or a set, as in
/// `f({super.name})`, is none.
bool isNamedSuperParameter(String text, LspPosition position) =>
    DartNames._withMarks(text)._isNamedSuperParameter(position);

/// {@template dart_names}
/// The names in a Dart text whose lines end with `\n`: identifiers in code and in the
/// interpolations of strings, without the keywords. It is a lexer, not a parser: one pass over the
/// text, which may be unfinished, then a binary search for every question. Whether a word such as
/// `show` is a keyword is told from the characters around it.
///
/// No Flutter here: it is measured on its own.
/// {@endtemplate}
final class DartNames {
  /// {@macro dart_names}
  DartNames(this._text) : _marks = null {
    _read();
  }

  DartNames._withMarks(this._text) : _marks = <int>[] {
    _read();
  }

  final String _text;

  /// Where each line starts.
  final List<int> _lines = <int>[0];

  /// Where each word starts and ends, in order; keywords are told apart in [at].
  final List<int> _starts = <int>[];
  final List<int> _ends = <int>[];

  /// Where the brackets and the other signs of the code are, in order, without `.`, `@`, `<` and
  /// `>`; `null` when they are not asked for.
  final List<int>? _marks;

  /// The name that holds the character at [position]; `null` when there is none.
  LspRange? at(LspPosition position) {
    final LspPosition(:line, :character) = position;
    if (line < 0 || line >= _lines.length || character < 0) return null;
    final offset = _lines[line] + character;
    if (offset >= (line + 1 < _lines.length ? _lines[line + 1] : _text.length)) return null;

    // The last word that starts at or before the offset.
    var low = 0;
    var high = _starts.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_starts[middle] <= offset) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    if (low == 0 || offset >= _ends[low - 1]) return null;
    final start = _starts[low - 1];
    final end = _ends[low - 1];
    if (!_isName(low - 1)) return null;
    return LspRange(
      start: LspPosition(line: line, character: start - _lines[line]),
      end: LspPosition(line: line, character: end - _lines[line]),
    );
  }

  /// See [isNamedSuperParameter].
  bool _isNamedSuperParameter(LspPosition position) {
    final LspPosition(:line, :character) = position;
    if (line >= _lines.length) return false;
    final word = _starts.indexOf(_lines[line] + character);
    if (word < 0) return false;
    final int parameter;
    if (_wordAt(word) == 'super') {
      parameter = _starts[word];
    } else if (word > 0 &&
        _wordAt(word - 1) == 'super' &&
        _text.substring(_ends[word - 1], _starts[word]).trim() == '.') {
      parameter = _starts[word - 1];
    } else {
      return false;
    }

    final marks = _marks!;
    var i = marks.lastIndexWhere((mark) => mark < parameter);
    String at(int index) => _text[marks[index]];

    /// The innermost bracket open at [i], which goes before it; empty when there is none.
    String opening() {
      var closed = 0;
      while (i >= 0) {
        final mark = at(i--);
        if (')]}'.contains(mark)) closed++;
        if ('([{'.contains(mark) && --closed < 0) return mark;
      }
      return '';
    }

    if (opening() != '{' || opening() != '(') return false;
    var before = i;
    final body = opening();
    // In the header of a class; no other code outside of one can say `super`.
    if (body.isEmpty) return true;
    if (body != '{' || opening().isNotEmpty) return false;
    // In the body of a class: a member begins with the name before the `(`, or this is a call.
    for (var closed = 0; before >= 0; before--) {
      switch (at(before)) {
        // An annotation has arguments.
        case ')':
          closed++;
        case '(' when closed > 0:
          closed--;
        case _ when closed > 0:
          break;
        case '{' || '}' || ';':
          return true;
        case _:
          return false;
      }
    }
    // The brackets do not match.
    return false;
  }

  String _wordAt(int index) => _text.substring(_starts[index], _ends[index]);

  /// Whether the word at [index] is not a keyword.
  bool _isName(int index) {
    final start = _starts[index];
    final word = _text.substring(start, _ends[index]);
    if (_reserved.contains(word)) return false;
    final contextual = _contextual.contains(word);
    if (!contextual && word != 'type' && !_afterDot.contains(word)) return true;
    // `Theme.of`, `a..show()`, but not the spread of `...await a`.
    if (start > 0 && _text[start - 1] == '.' && !_text.startsWith('...', math.max(0, start - 3))) {
      return true;
    }
    if (word == 'type') return !_isAfterExtension(index);
    if (!contextual) return false;

    final next = _afterSpaces(_ends[index]);
    if (next == _text.length || _text.startsWith('=>', next)) return false;
    // A comment tells nothing.
    if (_text.startsWith('//', next) || _text.startsWith('/*', next)) return false;
    final after = _text[next];
    final touches = next == _ends[index];
    return switch ((word, after)) {
      ('get' || 'set', '(') => true,
      // `of(context)`, `static X of(BuildContext context)`; a keyword has a space: `on (int, int)`,
      // `required (int, int) p`, `when (a || b)`.
      (_, '(') => touches,
      // The guards `when !a`, `when -a > 0` and `when [a].contains(b)`, `library;` and
      // `extension<T> on A<T>`.
      ('when', '[') => touches,
      ('when', '!' || '-') || ('library', ';') || ('extension', '<') => false,
      _ => _followsName.contains(after),
    };
  }

  /// Whether only spaces are between the word at [index] and an `extension` before it.
  bool _isAfterExtension(int index) =>
      index > 0 &&
      _text.substring(_starts[index - 1], _ends[index - 1]) == 'extension' &&
      _afterSpaces(_ends[index - 1]) == _starts[index];

  /// The first character from [offset] on that is not a space or a line break.
  int _afterSpaces(int offset) {
    var i = offset;
    while (i < _text.length && _isSpace(_text.codeUnitAt(i))) {
      i++;
    }
    return i;
  }

  void _read() {
    final text = _text;
    final length = text.length;
    int at(int index) => index < length ? text.codeUnitAt(index) : -1;

    // The strings the reader is in, the innermost last, and for each `${` in them how many `{` are
    // open. As many of one as of the other: this is code; one string more: this is a string.
    final strings = <({int quote, bool multiline, bool raw})>[];
    final braces = <int>[];

    var i = 0;

    /// Goes over the word at [i].
    void skipWord({bool dollar = true}) {
      while (_isWord(at(i)) || (dollar && at(i) == _dollar)) {
        i++;
      }
    }

    void openString({required bool raw}) {
      final quote = at(i);
      final multiline = at(i + 1) == quote && at(i + 2) == quote;
      strings.add((quote: quote, multiline: multiline, raw: raw));
      i += multiline ? 3 : 1;
    }

    while (i < length) {
      final unit = text.codeUnitAt(i);
      if (unit == _newline) {
        _lines.add(++i);
        // A string of one line that is not finished ends with it.
        if (strings.length > braces.length && !strings.last.multiline) strings.removeLast();
        continue;
      }

      if (strings.length > braces.length) {
        final string = strings.last;
        if (unit == string.quote) {
          final closes = !string.multiline || (at(i + 1) == unit && at(i + 2) == unit);
          i += closes && string.multiline ? 3 : 1;
          if (closes) strings.removeLast();
        } else if (string.raw) {
          i++;
        } else if (unit == _backslash) {
          i += at(i + 1) == _newline ? 1 : 2;
        } else if (unit == _dollar && at(i + 1) == _openBrace) {
          braces.add(0);
          _marks?.add(i + 1);
          i += 2;
        } else if (unit == _dollar && _isWord(at(i + 1)) && !_isDigit(at(i + 1))) {
          _starts.add(++i);
          skipWord(dollar: false);
          _ends.add(i);
        } else {
          i++;
        }
        continue;
      }

      if (_isDigit(unit)) {
        // With its letters: `0xFF`, `1e5`.
        skipWord();
      } else if (_isWord(unit) || unit == _dollar) {
        final start = i;
        skipWord();
        if (unit == _r && i == start + 1 && _isQuote(at(i))) {
          openString(raw: true);
        } else {
          _starts.add(start);
          _ends.add(i);
        }
      } else if (_isQuote(unit)) {
        openString(raw: false);
      } else if (unit == _slash && at(i + 1) == _slash) {
        final end = text.indexOf('\n', i);
        i = end < 0 ? length : end;
      } else if (unit == _slash && at(i + 1) == _star) {
        i = _afterComment(i);
      } else {
        if (braces.isNotEmpty) {
          if (unit == _openBrace) {
            braces.last++;
          } else if (unit == _closeBrace && --braces.last < 0) {
            braces.removeLast();
          }
        }
        if (_marks case final marks? when !_unmarked.contains(text[i])) marks.add(i);
        i++;
      }
    }
  }

  /// The end of the comment `/* … */` at [start], which can hold others.
  int _afterComment(int start) {
    final text = _text;
    var depth = 0;
    var i = start;
    while (i < text.length) {
      final unit = text.codeUnitAt(i);
      final next = i + 1 < text.length ? text.codeUnitAt(i + 1) : -1;
      if (unit == _slash && next == _star) {
        depth++;
        i += 2;
      } else if (unit == _star && next == _slash) {
        i += 2;
        if (--depth == 0) return i;
      } else {
        i++;
        if (unit == _newline) _lines.add(i);
      }
    }
    return i;
  }

  static const String _unmarked = ' \t\r.@<>';

  static const int _newline = 0x0A;
  static const int _dollar = 0x24;
  static const int _star = 0x2A;
  static const int _slash = 0x2F;
  static const int _backslash = 0x5C;
  static const int _r = 0x72;
  static const int _openBrace = 0x7B;
  static const int _closeBrace = 0x7D;

  static bool _isSpace(int unit) => unit == 0x20 || unit == 0x09 || unit == _newline;

  static bool _isQuote(int unit) => unit == 0x22 || unit == 0x27;

  static bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

  /// A letter, a digit or `_`.
  static bool _isWord(int unit) =>
      (unit >= 0x61 && unit <= 0x7A) ||
      (unit >= 0x41 && unit <= 0x5A) ||
      _isDigit(unit) ||
      unit == 0x5F;
}
