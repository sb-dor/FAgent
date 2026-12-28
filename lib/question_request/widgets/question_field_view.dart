import 'package:flutter_code_agent/_core/acp/question_form.dart';
import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_text.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/question_request/widgets/controllers/question_draft.dart';
import 'package:material_ui/material_ui.dart';

/// {@template question_field_view}
/// One field of a question card: its name, the question, and what answers it.
/// {@endtemplate}
class QuestionFieldView extends StatelessWidget {
  /// {@macro question_field_view}
  const QuestionFieldView({
    required this.field,
    required this.draft,
    required this.onSubmitted,
    this.showKeys = false,
    this.onPicked,
    super.key,
  });

  /// The field.
  final QuestionField field;

  /// The answer being made.
  final QuestionDraft draft;

  /// Enter was pressed in a text.
  final VoidCallback onSubmitted;

  /// The keys work in this field: the options show their digits.
  final bool showKeys;

  /// An option was clicked.
  final VoidCallback? onPicked;

  /// What is wrong with the answer, in words.
  String? _error(BuildContext context) {
    final localization = Localization.of(context);
    final asked = field;
    return switch ((draft.problem(field.key), asked)) {
      (QuestionProblem.number, _) => localization.questionInvalidNumber,
      (QuestionProblem.tooShort, QuestionTextField(:final int minLength)) =>
        localization.questionTooShort(minLength),
      (QuestionProblem.tooLong, QuestionTextField(:final int maxLength)) =>
        localization.questionTooLong(maxLength),
      (QuestionProblem.format, _) => localization.questionInvalidFormat,
      (QuestionProblem.tooFew, QuestionChoiceField(:final int minItems)) =>
        localization.questionTooFew(minItems),
      (QuestionProblem.tooMany, QuestionChoiceField(:final int maxItems)) =>
        localization.questionTooMany(maxItems),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = context.colors;
    final title = field.title;
    final question = field.question;
    final asked = field;
    final error = _error(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (title != null)
          Text(
            field.required ? '$title *' : title,
            style: textTheme.labelSmall?.copyWith(color: colors.muted),
          ),
        if (question != null) Text(question, style: textTheme.bodyMedium),
        const SizedBox(height: 4),
        switch (asked) {
          QuestionChoiceField() => _Choice(
            field: asked,
            draft: draft,
            showKeys: showKeys,
            onPicked: onPicked,
            onSubmitted: onSubmitted,
          ),
          QuestionTextField(:final format) => _DraftText(
            draft: draft,
            fieldKey: field.key,
            secret: field.secret,
            hint: format?.example,
            error: error,
            onSubmitted: onSubmitted,
          ),
          QuestionNumberField(:final minimum, :final maximum) => _DraftText(
            draft: draft,
            fieldKey: field.key,
            secret: field.secret,
            hint: switch ((minimum, maximum)) {
              (final num from, final num to) => '$from–$to',
              (final num from, null) => '≥ $from',
              (null, final num to) => '≤ $to',
              _ => null,
            },
            error: error,
            onSubmitted: onSubmitted,
          ),
          QuestionBooleanField() => Align(
            alignment: Alignment.centerLeft,
            child: Switch(
              value: draft.flag(field.key),
              onChanged: (value) => draft.setFlag(field.key, value: value),
            ),
          ),
        },
        if (asked is QuestionChoiceField && error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(error, style: textTheme.bodySmall?.copyWith(color: colors.danger)),
          ),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.field,
    required this.draft,
    required this.showKeys,
    required this.onPicked,
    required this.onSubmitted,
  });

  final QuestionChoiceField field;
  final QuestionDraft draft;
  final bool showKeys;
  final VoidCallback? onPicked;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (final (index, option) in field.options.indexed)
        _OptionRow(
          option: option,
          picked: draft.isPicked(field.key, option.value),
          multiple: field.multiple,
          highlighted: showKeys && field.multiple && draft.highlighted == index,
          digit: showKeys && index < 9 ? index + 1 : null,
          onTap: () {
            draft.pick(field.key, index);
            onPicked?.call();
          },
        ),
      if (field.noteKey case final String noteKey)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          child: Row(
            children: <Widget>[
              _Mark(picked: draft.isOther(field.key), multiple: field.multiple),
              const SizedBox(width: 8),
              Text(Localization.of(context).questionOther),
              const SizedBox(width: 8),
              Expanded(
                child: _DraftText(
                  draft: draft,
                  fieldKey: noteKey,
                  secret: field.secret,
                  hint: Localization.of(context).questionOtherHint,
                  onFocused: () {
                    // A text that is already there becomes the answer again.
                    if (draft.text(noteKey).trim().isNotEmpty) draft.pickOther(field.key);
                  },
                  onSubmitted: onSubmitted,
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.option,
    required this.picked,
    required this.multiple,
    required this.highlighted,
    required this.digit,
    required this.onTap,
  });

  final QuestionOption option;
  final bool picked;
  final bool multiple;

  /// The arrows stand on this option.
  final bool highlighted;

  /// The digit that picks the option; `null` shows none.
  final int? digit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.bodySmall?.copyWith(color: colors.muted);
    final preview = option.preview;
    return Semantics(
      button: true,
      checked: picked,
      inMutuallyExclusiveGroup: !multiple,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        // Not an InkWell: a click must not take the focus from the composer, whose keys answer.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: picked ? colors.accentSoft : null,
              border: Border.all(
                color: highlighted ? colors.accent : colors.accent.withValues(alpha: 0),
              ),
              borderRadius: BorderRadius.circular(AppRadius.small),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: _Mark(picked: picked, multiple: multiple),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(option.title, style: textTheme.bodyMedium),
                        if (option.description case final String description)
                          Text(description, style: muted),
                        if (picked && preview != null)
                          Padding(padding: const EdgeInsets.only(top: 6), child: _Preview(preview)),
                      ],
                    ),
                  ),
                  if (digit != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text('$digit', style: muted),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The radio button or checkbox of an option.
class _Mark extends StatelessWidget {
  const _Mark({required this.picked, required this.multiple});

  final bool picked;
  final bool multiple;

  @override
  Widget build(BuildContext context) => Icon(
    multiple
        ? (picked ? Icons.check_box : Icons.check_box_outline_blank)
        : (picked ? Icons.radio_button_checked : Icons.radio_button_unchecked),
    size: 18,
    color: picked ? context.colors.accent : context.colors.muted,
  );
}

/// The sketch an option carries: monospace, scrolled sideways instead of wrapped.
class _Preview extends StatelessWidget {
  const _Preview(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.colors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppRadius.small),
    ),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(8),
      child: Text(text, style: AppText.mono(context)),
    ),
  );
}

/// A text field over one text of a [QuestionDraft]; the text outlives the widget in the draft.
class _DraftText extends StatefulWidget {
  const _DraftText({
    required this.draft,
    required this.fieldKey,
    required this.secret,
    required this.onSubmitted,
    this.hint,
    this.error,
    this.onFocused,
  });

  final QuestionDraft draft;
  final String fieldKey;
  final bool secret;
  final VoidCallback onSubmitted;
  final String? hint;
  final String? error;
  final VoidCallback? onFocused;

  @override
  State<_DraftText> createState() => _DraftTextState();
}

class _DraftTextState extends State<_DraftText> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.draft.text(widget.fieldKey),
  );
  late final FocusNode _focus = FocusNode()..addListener(_onFocus);

  void _onFocus() {
    if (_focus.hasFocus) widget.onFocused?.call();
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    focusNode: _focus,
    obscureText: widget.secret,
    style: Theme.of(context).textTheme.bodyMedium,
    decoration: InputDecoration(
      isDense: true,
      hintText: widget.hint,
      errorText: widget.error,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    ),
    onChanged: (text) => widget.draft.setText(widget.fieldKey, text),
    // Enter keeps the focus here when the answer is not complete.
    onEditingComplete: () {},
    onSubmitted: (_) => widget.onSubmitted(),
  );
}
