import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/utils/line_diff.dart';
import 'package:flutter_code_agent/_core/widget/diff_view.dart';
import 'package:flutter_code_agent/change_comments/models/change_comment.dart';
import 'package:flutter_code_agent/change_comments/widgets/change_comment_card.dart';
import 'package:flutter_code_agent/change_comments/widgets/controllers/change_comments_draft.dart';
import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:material_ui/material_ui.dart';

/// {@template changes_diffs}
/// The diffs of a [file], with the [comments] on their lines. Comments whose line is no longer there
/// come first.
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
    final repeats = <int>[
      for (var i = 0; i < diffs.length; i++)
        diffs.take(i).where((diff) => _isSame(diff, diffs[i])).length,
    ];
    DiffPlace placeOf(int diff, int line) => DiffPlace(
      path: file.path,
      oldText: diffs[diff].oldText,
      newText: diffs[diff].newText,
      repeat: repeats[diff],
      line: line,
    );
    final gone = <DiffPlace>[
      if (comments != null)
        for (final place in comments.placesIn(file.path))
          if (!Iterable<int>.generate(diffs.length).any((i) => placeOf(i, place.line) == place))
            place,
    ];
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        for (final place in gone)
          ChangeCommentCard(draft: comments!, place: place, lineIsGone: true),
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
                      tooltip: Localization.of(context).commentAdd,
                      onAdd: (line) => comments.open(placeOf(i, line), lines[i]!),
                      below: (line) => ChangeCommentCard.maybe(comments, placeOf(i, line)),
                    ),
            ),
          ),
      ],
    );
  }

  static bool _isSame(ToolDiffContent a, ToolDiffContent b) =>
      a.newText == b.newText && a.oldText == b.oldText;
}
