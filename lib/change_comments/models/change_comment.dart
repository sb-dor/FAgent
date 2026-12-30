import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/utils/line_diff.dart';

/// {@template diff_place}
/// A line of a diff the agent made. Two places are equal when they are the same line of the same
/// change.
/// {@endtemplate}
@immutable
final class DiffPlace {
  /// {@macro diff_place}
  const DiffPlace({
    required this.path,
    required this.newText,
    required this.line,
    this.oldText,
    this.repeat = 0,
  });

  /// Absolute path of the file.
  final String path;

  /// Text before the change; `null` when the file is new.
  final String? oldText;

  /// Text after the change.
  final String newText;

  /// How many times the file had this very change before: an agent may make one again.
  final int repeat;

  /// Index among the lines of the diff.
  final int line;

  /// Another [line] of the same change.
  DiffPlace at(int line) =>
      DiffPlace(path: path, oldText: oldText, newText: newText, repeat: repeat, line: line);

  @override
  bool operator ==(Object other) =>
      other is DiffPlace &&
      other.line == line &&
      other.repeat == repeat &&
      other.path == path &&
      other.newText == newText &&
      other.oldText == oldText;

  @override
  int get hashCode => Object.hash(path, oldText, newText, repeat, line);
}

/// {@template change_comment}
/// What the user, or the agent that reviews, says about a line of a change.
/// {@endtemplate}
@immutable
final class ChangeComment {
  /// {@macro change_comment}
  const ChangeComment({
    required this.place,
    required this.excerpt,
    required this.text,
    this.isOfAgent = false,
  });

  /// The line.
  final DiffPlace place;

  /// The piece of the diff that ends with the line.
  final List<DiffLine> excerpt;

  /// The comment.
  final String text;

  /// The agent wrote it, and the user has not changed it.
  final bool isOfAgent;
}

/// How many lines of an excerpt come before its line.
const int _leadingLines = 3;

/// The piece of the diff [lines] that ends with [line].
List<DiffLine> excerptOf(List<DiffLine> lines, int line) => List<DiffLine>.unmodifiable(
  lines.sublist(line < _leadingLines ? 0 : line - _leadingLines, line + 1),
);
