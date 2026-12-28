import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/question_form.dart';

/// What Enter did in a [QuestionDraft].
enum QuestionStep {
  /// The keys work in another question now.
  moved,

  /// Everything is answered or passed: the answer can be sent.
  ready,

  /// The answer cannot be sent yet.
  incomplete,
}

/// Why an answer does not fit its field.
enum QuestionProblem {
  /// No number, or outside its range.
  number,

  /// Fewer characters than allowed.
  tooShort,

  /// More characters than allowed.
  tooLong,

  /// Not in the format or the pattern of the field.
  format,

  /// Fewer options than allowed.
  tooFew,

  /// More options than allowed.
  tooMany,
}

/// {@template question_draft}
/// The user's answer to one question card while it is being made: what is picked and typed, and
/// where the keyboard is.
///
/// Of a choice of one either an option or the user's own text ("Other") is the answer, never both;
/// the text stays in its field when an option is picked after it. Of a choice of several the text
/// joins the picks.
/// {@endtemplate}
final class QuestionDraft extends ChangeNotifier {
  /// {@macro question_draft}
  QuestionDraft(this.form) {
    for (final field in form.fields) {
      switch (field) {
        case QuestionChoiceField(:final initial):
          _picked[field.key] = <String>{...initial};
          _current ??= field;
        case QuestionTextField(:final initial):
          _texts[field.key] = initial;
        case QuestionNumberField(:final initial):
          _texts[field.key] = initial == null ? '' : '$initial';
        case QuestionBooleanField(:final initial):
          _flags[field.key] = initial;
      }
    }
  }

  /// What is asked.
  final QuestionForm form;

  final Map<String, Set<String>> _picked = <String, Set<String>>{};
  final Map<String, String> _texts = <String, String>{};
  final Map<String, bool> _flags = <String, bool>{};

  /// Choices of one whose answer is the user's own text.
  final Set<String> _other = <String>{};

  /// Choices the user left with Enter, answered or not.
  final Set<String> _passed = <String>{};

  QuestionChoiceField? _current;
  int _highlighted = -1;

  /// Key of the choice the arrows and the digits work in; `null` when the form has no choice.
  String? get current => _current?.key;

  /// The option the arrows stand on in a [current] choice of several; -1 before the first arrow.
  int get highlighted => _highlighted;

  /// Whether the option [value] of [key] is picked.
  bool isPicked(String key, String value) => _picked[key]?.contains(value) ?? false;

  /// Whether the user's own text is the answer of the choice [key], or a part of it.
  bool isOther(String key) => switch (_choice(key)) {
    final QuestionChoiceField field when field.multiple => _note(field) != null,
    _ => _other.contains(key),
  };

  /// The text typed for [key] (a text, a number, or the own text of a choice).
  String text(String key) => _texts[key] ?? '';

  /// The value of the switch [key].
  bool flag(String key) => _flags[key] ?? false;

  /// Picks option number [index] of the choice [key]; in a choice of several it is toggled.
  void pick(String key, int index) {
    final field = _choice(key);
    if (field == null || index < 0 || index >= field.options.length) return;
    final value = field.options[index].value;
    final picked = _picked[key]!;
    if (!field.multiple) {
      picked
        ..clear()
        ..add(value);
      _other.remove(key);
    } else if (!picked.remove(value)) {
      picked.add(value);
    }
    if (_current?.key != key) _highlighted = -1;
    _current = field;
    if (field.multiple) _highlighted = index;
    notifyListeners();
  }

  /// Makes the user's own text the answer of the choice [key].
  void pickOther(String key) {
    final field = _choice(key);
    if (field == null || field.multiple || !_other.add(key)) return;
    _picked[key]!.clear();
    _current = field;
    notifyListeners();
  }

  /// Sets the [text] typed for [key].
  void setText(String key, String text) {
    if (_texts[key] == text) return;
    _texts[key] = text;
    final choice = form.fields
        .whereType<QuestionChoiceField>()
        .where((field) => field.noteKey == key)
        .firstOrNull;
    if (choice != null && !choice.multiple && text.trim().isNotEmpty) {
      _other.add(choice.key);
      _picked[choice.key]!.clear();
    }
    notifyListeners();
  }

  /// Sets the switch [key].
  void setFlag(String key, {required bool value}) {
    if (_flags[key] == value) return;
    _flags[key] = value;
    notifyListeners();
  }

  /// What is wrong with the answer to [key]; `null` when it fits or there is none yet.
  QuestionProblem? problem(String key) {
    final field = form.fields.where((field) => field.key == key).firstOrNull;
    final typed = text(key).trim();
    switch (field) {
      case QuestionNumberField():
        return typed.isNotEmpty && _number(field) == null ? QuestionProblem.number : null;
      case QuestionTextField() when typed.isNotEmpty:
        final length = typed.runes.length;
        if (field.minLength case final int least when length < least) {
          return QuestionProblem.tooShort;
        }
        if (field.maxLength case final int most when length > most) return QuestionProblem.tooLong;
        final fits =
            (field.pattern?.hasMatch(typed) ?? true) && (field.format?.matches(typed) ?? true);
        return fits ? null : QuestionProblem.format;
      case QuestionChoiceField(multiple: true) when _picked[key]!.isNotEmpty:
        final count = _picked[key]!.length;
        if (field.minItems case final int least when count < least) return QuestionProblem.tooFew;
        if (field.maxItems case final int most when count > most) return QuestionProblem.tooMany;
        return null;
      case _:
        return null;
    }
  }

  /// The answer as the agent gets it; what is not answered is left out.
  Map<String, Object?> get content => <String, Object?>{
    for (final field in form.fields)
      ...switch (field) {
        QuestionChoiceField() => _choiceContent(field),
        QuestionTextField(:final key) => <String, Object?>{
          if (text(key).trim() case final String value when value.isNotEmpty) key: value,
        },
        QuestionNumberField(:final key) => <String, Object?>{key: ?_number(field)},
        QuestionBooleanField(:final key) => <String, Object?>{key: flag(key)},
      },
  };

  /// The answer can be sent: every required field has a valid value, and something is answered.
  bool get canAnswer {
    if (form.fields.isEmpty) return true;
    if (form.fields.any((field) => problem(field.key) != null)) return false;
    if (form.fields.any((field) => field.required && !_answered(field))) return false;
    return form.fields.any(_answered);
  }

  /// Moves [step] options in the [current] choice: a choice of one picks it, in a choice of several
  /// only the highlight moves. `false` when there is no choice.
  bool move(int step) {
    final field = _current;
    if (field == null || field.options.isEmpty) return false;
    final count = field.options.length;
    final from = field.multiple
        ? _highlighted
        : field.options.indexWhere((option) => isPicked(field.key, option.value));
    final to = from < 0 ? (step > 0 ? 0 : count - 1) : (from + step) % count;
    if (field.multiple) {
      _highlighted = to;
      notifyListeners();
    } else {
      pick(field.key, to);
    }
    return true;
  }

  /// Picks option [number] (from 1) of the [current] choice. `false` when it has no such option.
  bool pickNumber(int number) {
    final field = _current;
    if (field == null || number < 1 || number > field.options.length) return false;
    pick(field.key, number - 1);
    return true;
  }

  /// Toggles the highlighted option of a [current] choice of several. `false` when there is none.
  bool toggleHighlighted() {
    final field = _current;
    if (field == null || !field.multiple || _highlighted < 0) return false;
    pick(field.key, _highlighted);
    return true;
  }

  /// Enter: goes to a choice that is neither answered nor passed, first to the ones after the
  /// current; without one the answer is ready, or not complete.
  ///
  /// [from] is the field whose text had the keyboard; `null` when it was outside the card. Enter
  /// in the own text of a choice passes that choice, in any other text none.
  QuestionStep advance({String? from}) {
    if (from != null && problem(from) != null) return QuestionStep.incomplete;
    final left = from == null ? _current : _choice(from);
    if (left != null) _passed.add(left.key);
    final choices = form.fields.whereType<QuestionChoiceField>().toList();
    final at = left == null ? -1 : choices.indexOf(left);
    final open = <QuestionChoiceField>[
      ...choices.skip(at + 1),
      ...choices.take(at + 1),
    ].where((field) => !_answered(field)).toList();
    var next = open.where((field) => !_passed.contains(field.key)).firstOrNull;
    if (next == null) {
      if (canAnswer) return QuestionStep.ready;
      // Too much was passed: once more round the open ones.
      _passed.clear();
      next = open.where((field) => field != left).firstOrNull;
      if (next == null) return QuestionStep.incomplete;
    }
    _current = next;
    _highlighted = -1;
    notifyListeners();
    return QuestionStep.moved;
  }

  QuestionChoiceField? _choice(String key) =>
      form.fields.whereType<QuestionChoiceField>().where((field) => field.key == key).firstOrNull;

  /// The user's own text for [field], trimmed; `null` when there is none.
  String? _note(QuestionChoiceField field) {
    final note = field.noteKey == null ? '' : text(field.noteKey!).trim();
    return note.isEmpty ? null : note;
  }

  Map<String, Object?> _choiceContent(QuestionChoiceField field) {
    final picked = <String>[
      for (final option in field.options)
        if (isPicked(field.key, option.value)) option.value,
    ];
    final note = field.multiple || _other.contains(field.key) ? _note(field) : null;
    return <String, Object?>{
      if (picked.isNotEmpty) field.key: field.multiple ? picked : picked.first,
      ?field.noteKey: ?note,
    };
  }

  bool _answered(QuestionField field) => switch (field) {
    QuestionChoiceField() => _choiceContent(field).isNotEmpty,
    QuestionTextField(:final key) => text(key).trim().isNotEmpty,
    QuestionNumberField() => _number(field) != null,
    QuestionBooleanField() => true,
  };

  num? _number(QuestionNumberField field) {
    final typed = text(field.key).trim().replaceFirst(',', '.');
    final value = field.integer ? int.tryParse(typed) : double.tryParse(typed);
    if (value == null || !value.isFinite) return null;
    if (field.minimum case final num minimum when value < minimum) return null;
    if (field.maximum case final num maximum when value > maximum) return null;
    return value;
  }
}
