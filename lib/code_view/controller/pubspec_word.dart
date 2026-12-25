import 'package:flutter_code_agent/_core/dart_analysis/models/dart_completion.dart';
import 'package:flutter_code_agent/code_view/controller/completion_merge.dart';

/// {@template pubspec_word}
/// The word before the caret of a `pubspec.yaml`, and what is before it on its line: a key (a
/// package, `dependencies`), an entry of a list, or a value (a version).
///
/// Everywhere else the server either has nothing or offers what does not belong there: every
/// package in a comment and after `dependencies: `, the keys of the file in a block of text, the
/// version of a package for everything inside it (`git: `, `sdk: `).
/// {@endtemplate}
final class PubspecWord {
  /// {@macro pubspec_word}
  ///
  /// [before] is the text of the document line [line] up to the caret, [above] the lines above it,
  /// the nearest first.
  factory PubspecWord({
    required int line,
    required String before,
    required Iterable<String> above,
  }) {
    final text = wordBefore(before, _character);
    final prefix = before.substring(0, before.length - text.length);
    final key = _beforeValue.firstMatch(prefix)?[1];
    final belongs =
        (key != null || _beforeKey.hasMatch(prefix)) &&
        key != 'sdk' &&
        _allows(key, _enclosing(prefix, above));
    return PubspecWord._(line, prefix, text, belongs ? key : null, belongs);
  }

  PubspecWord._(this._line, this._prefix, this.text, this.key, this.isCompletable);

  static final RegExp _character = RegExp('[A-Za-z0-9_^.+-]');
  static final RegExp _word = RegExp('^${_character.pattern}*');

  /// Before a key or an entry of a list: the indentation, and the dash of the list.
  static final RegExp _beforeKey = RegExp(r'^\s*(?:- +)?$');

  /// Before a value: its key. One without indentation has a text or keys of its own.
  static final RegExp _beforeValue = RegExp(r'^\s+(?:- +)?([A-Za-z0-9_-]+): +$');

  /// A line that begins a block of text (`description: >-`).
  static final RegExp _textHeader = RegExp(r'(?::|^-) +[|>][0-9+-]*\s*(?:#.*)?$');

  static final RegExp _dependencies = RegExp(
    '^(?:dependencies|dev_dependencies|dependency_overrides):',
  );

  /// The lines the one that begins with [prefix] is inside of, by indentation, without theirs; the
  /// innermost first.
  static List<String> _enclosing(String prefix, Iterable<String> above) {
    final enclosing = <String>[];
    var indent = prefix.length - prefix.trimLeft().length;
    for (final line in above) {
      if (indent == 0) break;
      final text = line.trimLeft();
      final lineIndent = line.length - text.length;
      if (text.isEmpty || text.startsWith('#') || lineIndent >= indent) continue;
      enclosing.add(text);
      indent = lineIndent;
    }
    return enclosing;
  }

  /// Whether the value of [key], or a key when that is `null`, can be completed inside of
  /// [enclosing]: not in a block of text, and inside a package only its version.
  static bool _allows(String? key, List<String> enclosing) {
    if (enclosing.any(_textHeader.hasMatch)) return false;
    final inPackage = enclosing.length >= 2 && _dependencies.hasMatch(enclosing.last);
    return !inPackage || (enclosing.length == 2 && key == 'version');
  }

  final int _line;
  final String _prefix;

  /// The word; empty when there is none.
  final String text;

  /// The key whose value belongs here; `null` when none does.
  final String? key;

  /// The server can complete it.
  final bool isCompletable;

  /// The value of [key] belongs here.
  bool get isValue => key != null;

  /// Where [key] ends.
  LspPosition get keyEnd => LspPosition(line: _line, character: _prefix.indexOf(':'));

  /// Where the colon of the key is missing, with [after] behind the caret: at the end of the word,
  /// when nothing follows it on its line. `null` for a value, for an entry of a list and without a
  /// word.
  ///
  /// The server cannot read a file in which a word without one is the first of its keys, and has
  /// nothing to offer there.
  LspPosition? missingColon({required String after}) {
    final rest = _rest(after);
    final isKey = isCompletable && !isValue && _prefix.trim().isEmpty;
    if (!isKey || '$text$rest'.isEmpty || after.substring(rest.length).trim().isNotEmpty) {
      return null;
    }
    return LspPosition(line: _line, character: _prefix.length + text.length + rest.length);
  }

  /// Typing it opens the list: a value at once, a key from its second letter, because one letter
  /// begins too many packages.
  bool get opensList => isValue || (isCompletable && text.length >= 2);

  /// Whether [other] is in the same place, whatever is typed there.
  bool isWhere(PubspecWord other) => _line == other._line && _prefix == other._prefix;

  /// Whether it is [other], or [other] with more typed after it.
  bool continues(PubspecWord other) => isWhere(other) && text.startsWith(other.text);

  /// The entries of the [server] that fit the word: the one named exactly like it, then, in the
  /// server's order, those that start with it and the keys that contain it. A value has to start
  /// with it, as Enter after a whole `2.36.0` must not make it `^2.36.0`.
  ///
  /// None when the first one would leave the text as it is, with [after] behind the caret: Enter is
  /// for a new line then.
  List<DartCompletion> narrow(List<DartCompletion> server, {required String after}) {
    final items = mergeCompletions(
      before: '$_prefix$text',
      line: _line,
      server: <DartCompletion>[
        for (final item in server)
          if (_isKey(item) || item.filterText.startsWith(text)) item,
      ],
      snippets: null,
      wordCharacter: _character,
    );
    final exact = items.indexWhere(
      (item) => item.insertText.startsWith(text) && _withoutColon(item) == text,
    );
    if (exact > 0) items.insert(0, items.removeAt(exact));
    if (items.isNotEmpty && _newText(items.first, after) == '$text${_rest(after)}') {
      return const <DartCompletion>[];
    }
    return items;
  }

  /// [completion] in place of the whole word, the part of it in [after], the text after the caret,
  /// included.
  DartCompletion completed(DartCompletion completion, {required String after}) {
    final newText = _newText(completion, after);
    return DartCompletion(
      label: completion.label,
      kind: completion.kind,
      insertText: newText,
      isSnippet: completion.isSnippet,
      edit: LspTextEdit(
        range: LspRange(
          start: LspPosition(line: _line, character: _prefix.length),
          end: LspPosition(
            line: _line,
            character: _prefix.length + text.length + _rest(after).length,
          ),
        ),
        newText: newText,
      ),
    );
  }

  /// What [completion] puts in place of the word: before the colon of a key that is there already
  /// it brings none.
  static String _newText(DartCompletion completion, String after) =>
      after.startsWith(':', _rest(after).length)
      ? _withoutColon(completion)
      : completion.insertText;

  /// The part of the word in [after].
  static String _rest(String after) => _word.stringMatch(after)!;

  /// Whether [completion] inserts a key, which ends with its colon: the server sends `drift: ` and
  /// `assets:`.
  static bool _isKey(DartCompletion completion) =>
      completion.insertText.endsWith(': ') || completion.insertText.endsWith(':');

  static String _withoutColon(DartCompletion completion) => _isKey(completion)
      ? completion.insertText.substring(0, completion.insertText.lastIndexOf(':'))
      : completion.insertText;
}
