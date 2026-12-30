import 'package:flutter_code_agent/_core/utils/code_fence.dart';
import 'package:flutter_code_agent/change_comments/models/change_comment.dart';
import 'package:path/path.dart' as p;

/// Hands [comments] to the agent; in English, like the other texts the panes hand to it.
///
/// A line is shown by the piece of the diff around it: an agent reports what it replaced, not where
/// in the file that lies, so a line number would be a guess.
String changeCommentsRequest(List<ChangeComment> comments, {required String projectRoot}) {
  final files = <String, List<ChangeComment>>{};
  for (final comment in comments) {
    files.putIfAbsent(comment.place.path, () => <ChangeComment>[]).add(comment);
  }
  return <String>[
    'Comments on your changes. Each is about the last line of the piece of the diff above it.',
    for (final MapEntry(key: path, value: comments) in files.entries)
      <String>[
        inlineCode(
          projectRoot.isNotEmpty && p.isWithin(projectRoot, path)
              ? p.relative(path, from: projectRoot)
              : path,
        ),
        comments.map(_written).join('\n\n'),
      ].join('\n'),
  ].join('\n\n');
}

String _written(ChangeComment comment) =>
    '${fencedCode(comment.excerpt.join('\n'), language: 'diff')}\n${comment.text}';
