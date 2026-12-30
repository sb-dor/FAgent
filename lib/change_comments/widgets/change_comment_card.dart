import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/_core/widget/outlined_input.dart';
import 'package:flutter_code_agent/change_comments/models/change_comment.dart';
import 'package:flutter_code_agent/change_comments/widgets/controllers/change_comments_draft.dart';
import 'package:material_ui/material_ui.dart';

/// {@template change_comment_card}
/// The comment on the line at [place], or the field it is written in.
/// {@endtemplate}
class ChangeCommentCard extends StatelessWidget {
  /// {@macro change_comment_card}
  const ChangeCommentCard({required this.draft, required this.place, this.aside, super.key});

  /// The comments of the chat.
  final ChangeCommentsDraft draft;

  /// The line.
  final DiffPlace place;

  /// Why the card does not stand below its line, which it then shows itself.
  final String? aside;

  /// The card at [place], or `null` when nothing is said about that line.
  static ChangeCommentCard? maybe(ChangeCommentsDraft draft, DiffPlace place) =>
      draft.opened == place || draft.at(place) != null
      ? ChangeCommentCard(draft: draft, place: place)
      : null;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final comment = draft.at(place);
    return Container(
      margin: aside == null
          ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
          : const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colors.bg,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(AppRadius.medium),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (aside case final aside?) ..._line(context, aside, comment),
          if (draft.opened == place)
            _CommentField(draft: draft)
          else if (comment != null)
            _Written(draft: draft, comment: comment),
        ],
      ),
    );
  }

  List<Widget> _line(BuildContext context, String aside, ChangeComment? comment) {
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.muted);
    return <Widget>[
      Text(aside, style: small),
      if (comment != null)
        Text(
          comment.excerpt.last.toString(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: small?.copyWith(fontFamily: 'Menlo'),
        ),
      const SizedBox(height: 4),
    ];
  }
}

class _Written extends StatelessWidget {
  const _Written({required this.draft, required this.comment});

  final ChangeCommentsDraft draft;
  final ChangeComment comment;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    Widget button(IconData icon, String tooltip, VoidCallback onPressed) => IconButton(
      icon: Icon(icon),
      iconSize: 14,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 24, height: 24),
      padding: EdgeInsets.zero,
      onPressed: onPressed,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (comment.isOfAgent)
          Padding(
            padding: const EdgeInsets.only(top: 4, right: 6),
            child: Tooltip(
              message: localization.commentOfAgent,
              child: Icon(Icons.smart_toy_outlined, size: 14, color: context.colors.muted),
            ),
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              comment.text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.text),
            ),
          ),
        ),
        button(Icons.edit_outlined, localization.commentEdit, () => draft.edit(comment)),
        button(Icons.delete_outline, localization.commentDelete, () => draft.remove(comment.place)),
      ],
    );
  }
}

class _CommentField extends StatelessWidget {
  const _CommentField({required this.draft});

  final ChangeCommentsDraft draft;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.enter): draft.submit,
            const SingleActivator(LogicalKeyboardKey.numpadEnter): draft.submit,
            const SingleActivator(LogicalKeyboardKey.enter, meta: true): draft.submit,
            const SingleActivator(LogicalKeyboardKey.escape): draft.close,
          },
          child: TextField(
            controller: draft.field,
            autofocus: true,
            minLines: 1,
            maxLines: 6,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.text),
            decoration: outlinedInput(context, hint: localization.commentHint),
            cursorColor: colors.accent,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            CompactButton(primary: true, label: localization.commentSave, onPressed: draft.submit),
            CompactButton(label: localization.cancel, onPressed: draft.close),
          ],
        ),
      ],
    );
  }
}
