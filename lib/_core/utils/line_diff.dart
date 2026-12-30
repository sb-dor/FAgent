// ignore_for_file: avoid_classes_with_only_static_members

import 'dart:isolate';

import 'package:meta/meta.dart';

/// Kind of a diff line.
enum DiffLineKind {
  /// Present on both sides.
  same,

  /// Only in the old text.
  removed,

  /// Only in the new text.
  added,
}

/// One line of a unified diff.
@immutable
final class DiffLine {
  /// Creates a diff line.
  const DiffLine(this.kind, this.text);

  /// Whether the line was kept, removed or added.
  final DiffLineKind kind;

  /// Line text without the newline.
  final String text;

  @override
  bool operator ==(Object other) => other is DiffLine && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  /// What stands before the text in a unified diff.
  String get mark => switch (kind) {
    DiffLineKind.same => ' ',
    DiffLineKind.removed => '-',
    DiffLineKind.added => '+',
  };

  @override
  String toString() => '$mark$text';
}

/// Line diff for the edit cards (LCS; agent edits are small).
abstract final class LineDiff {
  /// Above this many cells the LCS table is skipped and the change is shown
  /// as all old lines removed, all new lines added.
  static const int maxCells = 4000000;

  /// Up to this many cells the diff is computed on the calling isolate; above
  /// it [computeAsync] moves it to a background isolate.
  static const int syncCells = 40000;

  /// Size of the LCS table of [oldText] and [newText].
  static int cells(String? oldText, String newText) {
    final before = oldText == null || oldText.isEmpty ? 0 : '\n'.allMatches(oldText).length + 1;
    final after = newText.isEmpty ? 0 : '\n'.allMatches(newText).length + 1;
    return before * after;
  }

  /// [compute], on a background isolate when the table is above [syncCells].
  static Future<List<DiffLine>> computeAsync(String? oldText, String newText) async {
    if (cells(oldText, newText) <= syncCells) return compute(oldText, newText);
    return Isolate.run(() => compute(oldText, newText));
  }

  /// The change from [oldText] to [newText] without a diff: every old line removed, every new
  /// line added. [compute] returns it above [maxCells].
  static List<DiffLine> allChanged(String? oldText, String newText) => _allChanged(
    oldText == null || oldText.isEmpty ? const <String>[] : oldText.split('\n'),
    newText.isEmpty ? const <String>[] : newText.split('\n'),
  );

  static List<DiffLine> _allChanged(List<String> before, List<String> after) => <DiffLine>[
    for (final line in before) DiffLine(DiffLineKind.removed, line),
    for (final line in after) DiffLine(DiffLineKind.added, line),
  ];

  /// Diff of [oldText] (`null` for a new file) and [newText].
  static List<DiffLine> compute(String? oldText, String newText) {
    final before = oldText == null || oldText.isEmpty ? const <String>[] : oldText.split('\n');
    final after = newText.isEmpty ? const <String>[] : newText.split('\n');
    if (before.length * after.length > maxCells) return _allChanged(before, after);
    // lcs[i][j]: length of the LCS of before[i..] and after[j..].
    final lcs = List<List<int>>.generate(
      before.length + 1,
      (_) => List<int>.filled(after.length + 1, 0),
    );
    for (var i = before.length - 1; i >= 0; i--) {
      for (var j = after.length - 1; j >= 0; j--) {
        lcs[i][j] = before[i] == after[j]
            ? lcs[i + 1][j + 1] + 1
            : (lcs[i + 1][j] >= lcs[i][j + 1] ? lcs[i + 1][j] : lcs[i][j + 1]);
      }
    }
    final lines = <DiffLine>[];
    var i = 0;
    var j = 0;
    while (i < before.length && j < after.length) {
      if (before[i] == after[j]) {
        lines.add(DiffLine(DiffLineKind.same, before[i]));
        i++;
        j++;
      } else if (lcs[i + 1][j] >= lcs[i][j + 1]) {
        lines.add(DiffLine(DiffLineKind.removed, before[i++]));
      } else {
        lines.add(DiffLine(DiffLineKind.added, after[j++]));
      }
    }
    while (i < before.length) {
      lines.add(DiffLine(DiffLineKind.removed, before[i++]));
    }
    while (j < after.length) {
      lines.add(DiffLine(DiffLineKind.added, after[j++]));
    }
    return lines;
  }

  /// Number of added and removed lines.
  static ({int added, int removed}) stats(List<DiffLine> lines) => (
    added: lines.where((l) => l.kind == DiffLineKind.added).length,
    removed: lines.where((l) => l.kind == DiffLineKind.removed).length,
  );
}
