import 'package:meta/meta.dart';

/// {@template question_form}
/// What an agent (or an MCP server through it) asks the user with `elicitation/create`: a message
/// and the fields of its `requestedSchema`.
///
/// Claude sends its questions this way, Codex its user input requests, and both pass the forms of
/// MCP servers on. A free text that belongs to a choice (`<key>_custom` of Claude, the `user_note`
/// of Codex) is the [QuestionChoiceField.noteKey] of that choice, not a field.
/// {@endtemplate}
@immutable
final class QuestionForm {
  /// {@macro question_form}
  const QuestionForm({required this.message, required this.fields});

  /// Reads the raw params of the request. `null` when the app cannot show the form: another mode
  /// than `form`, or a field of a type it does not know.
  static QuestionForm? parse(Map<String, Object?> params) {
    if (params['mode'] != 'form') return null;
    final schema = _map(params['requestedSchema']);
    if (schema == null) return null;
    final properties = _map(schema['properties']) ?? const <String, Object?>{};
    final required = <Object?>{...?_list(schema['required'])};
    final notes = <String, String>{
      for (final MapEntry(:key, :value) in properties.entries)
        if (_noteOf(key, _map(value), properties) case final String question) question: key,
    };
    final fields = <QuestionField>[];
    for (final MapEntry(:key, :value) in properties.entries) {
      if (notes.containsValue(key)) continue;
      final json = _map(value);
      if (json == null) return null;
      final field = _field(key, json, required: required.contains(key), noteKey: notes[key]);
      if (field == null) return null;
      fields.add(field);
    }
    return QuestionForm(message: _string(params['message']) ?? '', fields: fields);
  }

  /// What the agent asks; with one question of Claude this is the question itself.
  final String message;

  /// The fields in the order of the form; empty when the form only asks to confirm [message].
  final List<QuestionField> fields;

  /// Keys whose values must not be written down.
  Set<String> get secretKeys => <String>{
    for (final field in fields)
      if (field.secret) ...<String>{
        field.key,
        if (field case QuestionChoiceField(:final String noteKey)) noteKey,
      },
  };

  /// The choice [key] is the free text of, if it is one.
  static String? _noteOf(String key, Map<String, Object?>? json, Map<String, Object?> properties) {
    if (json == null || json['type'] != 'string' || _options(json) != null) return null;
    final codex = _codexMeta(json);
    final question = codex?['role'] == 'user_note'
        ? _string(codex?['questionId'])
        : key.endsWith(_customSuffix)
        ? key.substring(0, key.length - _customSuffix.length)
        : null;
    final choice = _map(properties[question]);
    return choice == null || (_options(choice) ?? _itemOptions(choice)) == null ? null : question;
  }

  static const String _customSuffix = '_custom';

  /// Claude's `_meta` key of an option.
  static const String _optionMetaKey = '_claude/askUserQuestionOption';

  static QuestionField? _field(
    String key,
    Map<String, Object?> json, {
    required bool required,
    required String? noteKey,
  }) {
    final codex = _codexMeta(json);
    // Codex puts the question in `title` and its short name in `description`; the others the
    // other way round.
    final short = _string(json[codex == null ? 'title' : 'description']);
    final question = _string(json[codex == null ? 'description' : 'title']);
    final title = short ?? (question == null ? key : null);
    final secret = codex?['isSecret'] == true;
    final options = _options(json) ?? _itemOptions(json);
    if (options != null) {
      final initial = json['default'];
      return QuestionChoiceField(
        key: key,
        title: title,
        question: question,
        required: required,
        secret: secret,
        options: options,
        multiple: json['type'] == 'array',
        noteKey: noteKey,
        minItems: _count(json['minItems']),
        maxItems: _count(json['maxItems']),
        initial: <String>{
          for (final value in initial is List<Object?> ? initial : <Object?>[initial])
            if (value is String && options.any((option) => option.value == value)) value,
        },
      );
    }
    return switch (json['type']) {
      'string' => QuestionTextField(
        key: key,
        title: title,
        question: question,
        required: required,
        secret: secret,
        minLength: _count(json['minLength']),
        maxLength: _count(json['maxLength']),
        pattern: _pattern(json['pattern']),
        format: QuestionTextFormat.values
            .where((format) => format.schemaName == json['format'])
            .firstOrNull,
        initial: _string(json['default']) ?? '',
      ),
      'number' || 'integer' => QuestionNumberField(
        key: key,
        title: title,
        question: question,
        required: required,
        secret: secret,
        integer: json['type'] == 'integer',
        minimum: _number(json['minimum']),
        maximum: _number(json['maximum']),
        initial: _number(json['default']),
      ),
      'boolean' => QuestionBooleanField(
        key: key,
        title: title,
        question: question,
        required: required,
        secret: secret,
        initial: json['default'] == true,
      ),
      _ => null,
    };
  }

  /// The options of a single choice: titled (`oneOf`) or plain (`enum`).
  static List<QuestionOption>? _options(Map<String, Object?> json) =>
      json['type'] == 'string' ? _optionList(json) : null;

  /// The options of a choice of several, in its `items`.
  static List<QuestionOption>? _itemOptions(Map<String, Object?> json) {
    final items = json['type'] == 'array' ? _map(json['items']) : null;
    return items == null ? null : _optionList(items);
  }

  static List<QuestionOption>? _optionList(Map<String, Object?> json) {
    final titled = _list(json['oneOf']) ?? _list(json['anyOf']);
    if (titled != null) {
      return <QuestionOption>[
        for (final option in titled.map(_map))
          if (_string(option?['const']) case final String value)
            QuestionOption(
              value: value,
              title: _string(option?['title']) ?? value,
              description: _string(option?['description']),
              preview: _string(_map(_map(option?['_meta'])?[_optionMetaKey])?['preview']),
            ),
      ];
    }
    final values = _list(json['enum']);
    if (values == null) return null;
    final names = _list(json['enumNames']) ?? const <Object?>[];
    return <QuestionOption>[
      for (final (index, value) in values.indexed)
        if (value is String)
          QuestionOption(
            value: value,
            title: (index < names.length ? _string(names[index]) : null) ?? value,
          ),
    ];
  }

  static Map<String, Object?>? _codexMeta(Map<String, Object?> json) =>
      _map(_map(json['_meta'])?['codex']);

  static Map<String, Object?>? _map(Object? value) =>
      value is Map<Object?, Object?> ? value.cast<String, Object?>() : null;

  static List<Object?>? _list(Object? value) => value is List<Object?> ? value : null;

  static String? _string(Object? value) => value is String && value.isNotEmpty ? value : null;

  static num? _number(Object? value) => value is num && value.isFinite ? value : null;

  static int? _count(Object? value) => value is int && value >= 0 ? value : null;

  /// The pattern of a text; one that cannot be read limits nothing.
  static RegExp? _pattern(Object? value) {
    final source = _string(value);
    if (source == null) return null;
    try {
      return RegExp(source, unicode: true);
    } on FormatException {
      return null;
    }
  }
}

/// One thing a [QuestionForm] asks for.
@immutable
sealed class QuestionField {
  const QuestionField({
    required this.key,
    required this.title,
    required this.question,
    required this.required,
    required this.secret,
  });

  /// The key of the answer.
  final String key;

  /// A short name of the field; `null` when the agent gave only the [question].
  final String? title;

  /// The question itself, or what the field is for.
  final String? question;

  /// The form cannot be answered without it.
  final bool required;

  /// The answer is obscured on screen and never written down.
  final bool secret;
}

/// Pick one of the [options], or several.
final class QuestionChoiceField extends QuestionField {
  /// Creates a choice.
  const QuestionChoiceField({
    required super.key,
    required super.title,
    required super.question,
    required super.required,
    required super.secret,
    required this.options,
    required this.multiple,
    required this.noteKey,
    this.minItems,
    this.maxItems,
    this.initial = const <String>{},
  });

  /// What can be picked.
  final List<QuestionOption> options;

  /// Several options can be picked.
  final bool multiple;

  /// The key of the user's own text beside the options; `null` when the form takes none.
  final String? noteKey;

  /// The fewest options that can be picked, when any are.
  final int? minItems;

  /// The most options that can be picked.
  final int? maxItems;

  /// Values picked from the start.
  final Set<String> initial;
}

/// One option of a [QuestionChoiceField].
@immutable
final class QuestionOption {
  /// Creates an option.
  const QuestionOption({required this.value, required this.title, this.description, this.preview});

  /// What is sent when it is picked.
  final String value;

  /// Its name.
  final String title;

  /// What it means.
  final String? description;

  /// A sketch of the result (code, a layout in text), for monospace.
  final String? preview;
}

/// What the text of a [QuestionTextField] must be.
enum QuestionTextFormat {
  /// An e-mail address.
  email('email', 'name@example.com'),

  /// An address with its scheme.
  uri('uri', 'https://example.com'),

  /// A day.
  date('date', '2026-01-31'),

  /// A moment, with its time zone.
  dateTime('date-time', '2026-01-31T12:00:00Z');

  const QuestionTextFormat(this.schemaName, this.example);

  /// Its name in the schema of the form.
  final String schemaName;

  /// How such a text looks.
  final String example;

  static final RegExp _email = RegExp(r'^[^\s@]+@[^\s@]+$');
  static final RegExp _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final RegExp _time = RegExp(
    r'^\d{2}:\d{2}:\d{2}(\.\d+)?(z|[+-]\d{2}:\d{2})$',
    caseSensitive: false,
  );

  /// Whether [text] is one.
  bool matches(String text) => switch (this) {
    email => _email.hasMatch(text),
    uri => Uri.tryParse(text)?.hasScheme ?? false,
    date => _isDate(text),
    dateTime =>
      text.length > 11 &&
          _isDate(text.substring(0, 10)) &&
          'Tt '.contains(text[10]) &&
          _time.hasMatch(text.substring(11)),
  };

  /// A day that exists: `DateTime` turns February 31 into March 3.
  static bool _isDate(String text) =>
      _date.hasMatch(text) &&
      (DateTime.tryParse(text)?.toIso8601String().startsWith(text) ?? false);
}

/// A line of text.
final class QuestionTextField extends QuestionField {
  /// Creates a text field.
  const QuestionTextField({
    required super.key,
    required super.title,
    required super.question,
    required super.required,
    required super.secret,
    this.minLength,
    this.maxLength,
    this.pattern,
    this.format,
    this.initial = '',
  });

  /// The fewest characters allowed.
  final int? minLength;

  /// The most characters allowed.
  final int? maxLength;

  /// What the text must match.
  final RegExp? pattern;

  /// What the text must be.
  final QuestionTextFormat? format;

  /// The text from the start.
  final String initial;
}

/// A number.
final class QuestionNumberField extends QuestionField {
  /// Creates a number field.
  const QuestionNumberField({
    required super.key,
    required super.title,
    required super.question,
    required super.required,
    required super.secret,
    required this.integer,
    this.minimum,
    this.maximum,
    this.initial,
  });

  /// Only whole numbers.
  final bool integer;

  /// The smallest number allowed.
  final num? minimum;

  /// The largest number allowed.
  final num? maximum;

  /// The number from the start.
  final num? initial;
}

/// Yes or no.
final class QuestionBooleanField extends QuestionField {
  /// Creates a switch.
  const QuestionBooleanField({
    required super.key,
    required super.title,
    required super.question,
    required super.required,
    required super.secret,
    this.initial = false,
  });

  /// The value from the start.
  final bool initial;
}
