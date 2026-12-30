import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/utils/line_diff.dart';
import 'package:flutter_code_agent/_core/widget/diff_view.dart';
import 'package:flutter_code_agent/change_comments/models/change_comment.dart';
import 'package:flutter_code_agent/change_comments/models/find_line.dart';
import 'package:flutter_code_agent/change_comments/widgets/change_comment_card.dart';
import 'package:flutter_code_agent/change_comments/widgets/controllers/change_comments_draft.dart';
import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:material_ui/material_ui.dart';

/// {@template changes_diffs}
/// The diffs of a [file], with the [comments] on their lines. Comments whose line is not shown come
/// first.
/// {@endtemplate}
class ChangesDiffs extends StatelessWidget {
  /// {@macro changes_diffs}
  const ChangesDiffs({required this.file, required this.lines, required this.comments, super.key});

  /// The file.
  final ChangedFile file;

  /// The lines of each of its diffs; `null` while they are being computed.
  final List<List<DiffLine>?> lines;

  /// The comments of the chat; `null` when nobody would get them.
  final ChangeCommentsDraft? comments;

  @override
  Widget build(BuildContext context) {
    final diffs = file.diffs;
    final comments = this.comments;
    final starts = <DiffPlace>[for (var i = 0; i < diffs.length; i++) placeIn(file, i, 0)];
    final localization = Localization.of(context);
    String? asideOf(DiffPlace place) => !starts.any((start) => start.at(place.line) == place)
        ? localization.commentLineGone
        : place.line >= DiffView.shownLines
        ? localization.commentLineBelow
        : null;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        if (comments != null)
          for (final place in comments.placesIn(file.path))
            if (asideOf(place) case final aside?)
              ChangeCommentCard(draft: comments, place: place, aside: aside),
        for (final (i, diff) in diffs.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DiffView(
              path: diff.path,
              oldText: diff.oldText,
              newText: diff.newText,
              lines: lines[i],
              notes: comments == null
                  ? null
                  : DiffNotes(
                      tooltip: localization.commentAdd,
                      onAdd: (line) => comments.open(starts[i].at(line), lines[i]!),
                      below: (line) => ChangeCommentCard.maybe(comments, starts[i].at(line)),
                    ),
            ),
          ),
      ],
    );
  }
}
