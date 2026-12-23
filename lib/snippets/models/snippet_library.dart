import 'package:flutter_code_agent/snippets/models/snippet_file_reader.dart';
import 'package:flutter_code_agent/snippets/models/snippet_template.dart';
import 'package:meta/meta.dart';

/// The state of the user's snippet file.
@immutable
sealed class UserSnippets {
  const UserSnippets();
}

/// There is no file.
final class UserSnippets$Missing extends UserSnippets {
  /// Creates the state.
  const UserSnippets$Missing();

  @override
  bool operator ==(Object other) => other is UserSnippets$Missing;

  @override
  int get hashCode => (UserSnippets$Missing).hashCode;

  @override
  String toString() => 'UserSnippets.missing()';
}

/// The file was read.
final class UserSnippets$Loaded extends UserSnippets {
  /// Creates the state.
  const UserSnippets$Loaded(this.count);

  /// How many snippets it has.
  final int count;

  @override
  bool operator ==(Object other) => other is UserSnippets$Loaded && other.count == count;

  @override
  int get hashCode => count.hashCode;

  @override
  String toString() => 'UserSnippets.loaded($count)';
}

/// The file cannot be read (no permission); the snippets of the last good read stay in use.
final class UserSnippets$Unreadable extends UserSnippets {
  /// Creates the state.
  const UserSnippets$Unreadable();

  @override
  bool operator ==(Object other) => other is UserSnippets$Unreadable;

  @override
  int get hashCode => (UserSnippets$Unreadable).hashCode;

  @override
  String toString() => 'UserSnippets.unreadable()';
}

/// The file has a mistake; the snippets of the last good read stay in use.
final class UserSnippets$Broken extends UserSnippets {
  /// Creates the state.
  const UserSnippets$Broken(this.line, this.problem);

  /// The line of the problem, from 1.
  final int line;

  /// What is wrong there.
  final SnippetFileProblem problem;

  @override
  bool operator ==(Object other) =>
      other is UserSnippets$Broken && other.line == line && other.problem == problem;

  @override
  int get hashCode => Object.hash(line, problem);

  @override
  String toString() => 'UserSnippets.broken($line, ${problem.name})';
}

/// {@template snippet_library}
/// Every snippet the editor can offer, and the state of the user's file.
/// {@endtemplate}
@immutable
final class SnippetLibrary {
  /// {@macro snippet_library}
  SnippetLibrary({
    this.builtin = const <SnippetTemplate>[],
    this.user = const <SnippetTemplate>[],
    this.file = const UserSnippets$Missing(),
  }) : _all = SnippetIndex(builtin: builtin, user: user),
       _usersOnly = SnippetIndex(user: user);

  /// The snippets that come with the app.
  final List<SnippetTemplate> builtin;

  /// The user's own snippets.
  final List<SnippetTemplate> user;

  /// The state of the file [user] comes from.
  final UserSnippets file;

  final SnippetIndex _all;
  final SnippetIndex _usersOnly;

  /// The snippets by their short names, with or without the [builtin] ones. Both are built with the
  /// library, so that no keystroke has to wait for one.
  SnippetIndex index({required bool builtin}) => builtin ? _all : _usersOnly;
}

/// A snippet found by its short name [prefix]; [user] tells the user's own from a built-in one.
typedef SnippetMatch = ({SnippetTemplate template, String prefix, bool user});

/// {@template snippet_index}
/// Finds snippets by the beginning of their short names. A short name the user took is not found
/// for a built-in snippet.
/// {@endtemplate}
final class SnippetIndex {
  /// {@macro snippet_index}
  SnippetIndex({
    List<SnippetTemplate> builtin = const <SnippetTemplate>[],
    List<SnippetTemplate> user = const <SnippetTemplate>[],
  }) : _userNames = <String>{for (final template in user) ...template.prefixes} {
    for (final template in user) {
      for (final prefix in template.prefixes) {
        _add((template: template, prefix: prefix, user: true));
      }
    }
    for (final template in builtin) {
      for (final prefix in template.prefixes) {
        if (!isUserName(prefix)) _add((template: template, prefix: prefix, user: false));
      }
    }
  }

  /// The fewest characters that find a snippet.
  static const int minWordLength = 2;

  /// The names by their first character in lower case: the user's first, then in the order of the
  /// files.
  final Map<int, List<({String lowerCase, SnippetMatch match})>> _names =
      <int, List<({String lowerCase, SnippetMatch match})>>{};

  final Set<String> _userNames;

  int _longest = 0;

  /// Whether one of the user's snippets has the short name [name].
  bool isUserName(String name) => _userNames.contains(name);

  void _add(SnippetMatch match) {
    final lowerCase = match.prefix.toLowerCase();
    if (lowerCase.isEmpty) return;
    (_names[lowerCase.codeUnitAt(0)] ??= []).add((lowerCase: lowerCase, match: match));
    if (match.prefix.length > _longest) _longest = match.prefix.length;
  }

  /// The snippets for the word at the end of [before], the caret's line up to the caret, and where
  /// that word starts; `null` without any.
  ///
  /// The word is the longest text that begins a short name, whatever its case. One that begins with
  /// a letter, a digit, `_` or `$` does not start inside another word; one that begins with a
  /// symbol is the first thing on its line. A template comes once: with the name that is the word,
  /// else with its first that fits. The template with exactly that name is first, then come the
  /// user's.
  ({int start, List<SnippetMatch> matches})? matchesBefore(String before) {
    final earliest = before.length > _longest ? before.length - _longest : 0;
    for (var start = earliest; start <= before.length - minWordLength; start++) {
      if (!_canStart(before, start)) continue;
      final matches = _matches(before.substring(start));
      if (matches.isNotEmpty) return (start: start, matches: matches);
    }
    return null;
  }

  List<SnippetMatch> _matches(String word) {
    final lowerCase = word.toLowerCase();
    final names = _names[lowerCase.codeUnitAt(0)];
    if (names == null) return const <SnippetMatch>[];
    final found = <SnippetTemplate, SnippetMatch>{};
    for (final (lowerCase: name, :match) in names) {
      if (!name.startsWith(lowerCase)) continue;
      if (match.prefix == word) {
        found[match.template] = match;
      } else {
        found.putIfAbsent(match.template, () => match);
      }
    }
    return <SnippetMatch>[
      for (final match in found.values)
        if (match.prefix == word) match,
      for (final match in found.values)
        if (match.prefix != word) match,
    ];
  }

  static final RegExp _wordCharacter = RegExp(r'[\p{L}\p{N}_$]', unicode: true);

  static bool _canStart(String before, int start) => _wordCharacter.hasMatch(before[start])
      ? start == 0 || !_wordCharacter.hasMatch(before[start - 1])
      : before.substring(0, start).trim().isEmpty;
}
