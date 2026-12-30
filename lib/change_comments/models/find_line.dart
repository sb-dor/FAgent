import 'package:flutter_code_agent/_core/utils/line_diff.dart';
import 'package:flutter_code_agent/change_comments/models/change_comment.dart';
import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';

/// What [findLine] came to.
sealed class LineSearch {
  const LineSearch();
}

/// The line is there.
final class LineFound extends LineSearch {
  /// Creates the result.
  const LineFound({required this.place, required this.excerpt});

  /// The line.
  final DiffPlace place;

  /// The piece of the diff that ends with it.
  final List<DiffLine> excerpt;
}

/// No change of the file has the code.
final class LineNotFound extends LineSearch {
  /// Creates the result.
  const LineNotFound();
}

/// The latest change with the code has it [count] times.
final class LineAmbiguous extends LineSearch {
  /// Creates the result.
  const LineAmbiguous(this.count);

  /// How many times.
  final int count;
}

/// The [line] of the [diff]-th change of [file].
DiffPlace placeIn(ChangedFile file, int diff, int line) {
  final change = file.diffs[diff];
  return DiffPlace(
    path: file.path,
    oldText: change.oldText,
    newText: change.newText,
    repeat: file.diffs
        .take(diff)
        .where((it) => it.newText == change.newText && it.oldText == change.oldText)
        .length,
    line: line,
  );
}

/// The last line of [code] in the changes of [file], the latest change first.
///
/// [code] is some lines in a row as they are after the change, or as they were before it. The spaces
/// around a line count only when that finds something.
Future<LineSearch> findLine(ChangedFile file, String code) async {
  final wanted = code.split('\n');
  while (wanted.isNotEmpty && wanted.last.trim().isEmpty) {
    wanted.removeLast();
  }
  while (wanted.isNotEmpty && wanted.first.trim().isEmpty) {
    wanted.removeAt(0);
  }
  if (wanted.isEmpty) return const LineNotFound();
  for (var diff = file.diffs.length - 1; diff >= 0; diff--) {
    final change = file.diffs[diff];
    final lines = await LineDiff.computeAsync(change.oldText, change.newText);
    for (final same in <bool Function(String, String)>[_isSame, _isSameTrimmed]) {
      final ends = _endsOf(wanted, lines, same);
      if (ends.length > 1) return LineAmbiguous(ends.length);
      if (ends.isNotEmpty) {
        final line = ends.single;
        return LineFound(place: placeIn(file, diff, line), excerpt: excerptOf(lines, line));
      }
    }
  }
  return const LineNotFound();
}

bool _isSame(String a, String b) => a.trimRight() == b.trimRight();

bool _isSameTrimmed(String a, String b) => a.trim() == b.trim();

/// The indexes in [lines] where [wanted] ends: in the new text, else in the old one. Where the change
/// touched one of them, the places it did not touch are not meant.
List<int> _endsOf(List<String> wanted, List<DiffLine> lines, bool Function(String, String) isSame) {
  for (final other in <DiffLineKind>[DiffLineKind.removed, DiffLineKind.added]) {
    final side = <int>[
      for (final (index, line) in lines.indexed)
        if (line.kind != other) index,
    ];
    final ends = <({int line, bool isChanged})>[
      for (var start = 0; start + wanted.length <= side.length; start++)
        if (Iterable<int>.generate(wanted.length)
            .every((i) => isSame(wanted[i], lines[side[start + i]].text)))
          (
            line: side[start + wanted.length - 1],
            isChanged: Iterable<int>.generate(wanted.length)
                .any((i) => lines[side[start + i]].kind != DiffLineKind.same),
          ),
    ];
    if (ends.isEmpty) continue;
    final changed = ends.where((end) => end.isChanged);
    return <int>[for (final end in changed.isEmpty ? ends : changed) end.line];
  }
  return const <int>[];
}
