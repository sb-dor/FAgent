import 'package:flutter_code_agent/_core/acp/question_form.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/generated/generated_localization.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/question_request/widgets/controllers/question_draft.dart';
import 'package:flutter_code_agent/question_request/widgets/question_field_view.dart';
import 'package:material_ui/material_ui.dart';

/// {@template question_actions}
/// What a question card needs from its chat.
/// {@endtemplate}
@immutable
final class QuestionActions {
  /// {@macro question_actions}
  const QuestionActions({
    required this.draftOf,
    required this.onAccept,
    required this.onAnswer,
    required this.onSkip,
    this.onPicked,
  });

  /// The answer being made to a question; kept while the card is scrolled out of the feed.
  final QuestionDraft Function(QuestionItem item) draftOf;

  /// Enter in the text of a field: goes to the next question, after the last one sends the answer.
  final void Function(QuestionItem item, QuestionField field) onAccept;

  /// Sends the answer.
  final ValueChanged<QuestionItem> onAnswer;

  /// Declines the question.
  final ValueChanged<QuestionItem> onSkip;

  /// An option was clicked: the chat takes the keyboard back to where the keys answer the card.
  final VoidCallback? onPicked;
}

/// {@template question_card}
/// The agent asks the user something: all questions of one request, with their options and fields.
/// Once answered, the card shows what was chosen.
///
/// On the [keyboardTarget] card ↑ ↓ and the digits pick, Enter answers and Esc skips; only that
/// card shows the hints.
/// {@endtemplate}
class QuestionCard extends StatelessWidget {
  /// {@macro question_card}
  const QuestionCard({required this.item, this.actions, this.keyboardTarget = false, super.key});

  /// The question.
  final QuestionItem item;

  /// Answers the card; `null` leaves it without fields and buttons.
  final QuestionActions? actions;

  /// The keys answer this card (it is the latest waiting request).
  final bool keyboardTarget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    final localization = Localization.of(context);
    final pending = item.state == QuestionState.pending;
    final actions = this.actions;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: pending ? colors.warnSoft : colors.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: pending ? colors.warn : colors.border),
        borderRadius: BorderRadius.circular(AppRadius.medium),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.help_outline, size: 18, color: pending ? colors.warn : colors.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.form.message.isEmpty ? localization.questionTitle : item.form.message,
                    style: theme.textTheme.labelLarge,
                  ),
                ),
              ],
            ),
            if (pending && actions != null)
              _PendingBody(item: item, actions: actions, keyboardTarget: keyboardTarget)
            else
              _Outcome(item: item),
          ],
        ),
      ),
    );
  }
}

class _PendingBody extends StatelessWidget {
  const _PendingBody({required this.item, required this.actions, required this.keyboardTarget});

  final QuestionItem item;
  final QuestionActions actions;
  final bool keyboardTarget;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final draft = actions.draftOf(item);
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final field in item.form.fields)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: QuestionFieldView(
                key: ValueKey<String>(field.key),
                field: field,
                draft: draft,
                showKeys: keyboardTarget && draft.current == field.key,
                onPicked: actions.onPicked,
                onSubmitted: () => actions.onAccept(item, field),
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: <Widget>[
              TextButton(
                onPressed: () => actions.onSkip(item),
                child: _WithHint(localization.questionSkip, keyboardTarget ? 'Esc' : null),
              ),
              FilledButton(
                onPressed: draft.canAnswer ? () => actions.onAnswer(item) : null,
                child: _WithHint(localization.questionAnswer, keyboardTarget ? '↵' : null),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What came of the question: the answers, or why there are none.
class _Outcome extends StatelessWidget {
  const _Outcome({required this.item});

  final QuestionItem item;

  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    final colors = context.colors;
    final small = Theme.of(context).textTheme.bodySmall;
    final muted = small?.copyWith(color: colors.muted);
    final outcome = switch (item.state) {
      QuestionState.pending => null,
      QuestionState.answered when item.form.fields.isEmpty => localization.questionAnswered,
      QuestionState.answered => null,
      QuestionState.skipped => localization.questionSkipped,
      QuestionState.cancelled => localization.permissionCancelled,
      QuestionState.stale => localization.permissionStale,
      QuestionState.unsupported => localization.questionUnsupported,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (outcome != null) Text(outcome, style: muted),
          if (item.state == QuestionState.answered)
            for (final field in item.form.fields)
              if (_answer(field, localization) case final String answer)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        if (item.form.fields.length > 1)
                          TextSpan(text: '${field.question ?? field.title}  ', style: muted),
                        TextSpan(text: answer, style: small),
                      ],
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  /// The answer to [field] in words; `null` when it was left open.
  String? _answer(QuestionField field, GeneratedLocalization localization) {
    final value = item.answers[field.key];
    final parts = <String>[
      ...switch ((field, value)) {
        (_, null) => const <String>[],
        (QuestionChoiceField(:final options), _) => <String>[
          for (final picked in value is List<Object?> ? value : <Object?>[value])
            options.where((option) => option.value == picked).firstOrNull?.title ?? '$picked',
        ],
        (QuestionBooleanField(), _) => <String>[
          if (value == true) localization.questionYes else localization.questionNo,
        ],
        _ => <String>['$value'],
      },
      if (field case QuestionChoiceField(:final String noteKey))
        if (item.answers[noteKey] case final Object note) '$note',
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }
}

/// Button label with the key that does the same, as a faded suffix.
class _WithHint extends StatelessWidget {
  const _WithHint(this.label, this.hint);

  final String label;
  final String? hint;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Flexible(child: Text(label)),
      if (hint case final String hint) ...<Widget>[
        const SizedBox(width: 8),
        Opacity(opacity: 0.7, child: Text(hint, style: const TextStyle(fontSize: 12))),
      ],
    ],
  );
}
