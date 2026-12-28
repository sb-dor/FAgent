import 'package:flutter_code_agent/_core/acp/question_form.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _params(
  Map<String, Object?> properties, {
  String message = 'Which storage?',
  List<String>? required,
  String mode = 'form',
}) => <String, Object?>{
  'mode': mode,
  'sessionId': 's0',
  'message': message,
  'requestedSchema': <String, Object?>{
    'type': 'object',
    'properties': properties,
    'required': ?required,
  },
};

const Map<String, Object?> _claudeCustom = <String, Object?>{
  'type': 'string',
  'title': 'Other',
  'description': 'Type your own answer (optional).',
};

void main() {
  test('one question of Claude: the message is the question, the free text its note', () {
    final form = QuestionForm.parse(
      _params(<String, Object?>{
        'question_0': <String, Object?>{
          'type': 'string',
          'title': 'Storage',
          'oneOf': <Object?>[
            <String, Object?>{
              'const': 'drift',
              'title': 'drift',
              'description': 'A table',
              '_meta': <String, Object?>{
                '_claude/askUserQuestionOption': <String, Object?>{'preview': 'class A {}'},
              },
            },
            <String, Object?>{'const': 'prefs', 'title': 'SharedPreferences'},
          ],
        },
        'question_0_custom': _claudeCustom,
      }),
    )!;

    expect(form.message, 'Which storage?');
    final field = form.fields.single as QuestionChoiceField;
    expect(field.key, 'question_0');
    expect(field.title, 'Storage');
    expect(field.question, isNull);
    expect(field.multiple, isFalse);
    expect(field.noteKey, 'question_0_custom');
    expect(field.options.map((o) => o.value), <String>['drift', 'prefs']);
    expect(field.options.first.description, 'A table');
    expect(field.options.first.preview, 'class A {}');
  });

  test('several questions keep their own text; a multi select takes several answers', () {
    final form = QuestionForm.parse(
      _params(<String, Object?>{
        'question_0': <String, Object?>{
          'type': 'string',
          'title': 'A',
          'description': 'First?',
          'oneOf': <Object?>[
            <String, Object?>{'const': 'x', 'title': 'x'},
          ],
        },
        'question_0_custom': _claudeCustom,
        'question_1': <String, Object?>{
          'type': 'array',
          'title': 'B',
          'description': 'Second?',
          'items': <String, Object?>{
            'anyOf': <Object?>[
              <String, Object?>{'const': 'y', 'title': 'y'},
              <String, Object?>{'const': 'z', 'title': 'z'},
            ],
          },
        },
        'question_1_custom': _claudeCustom,
      }),
    )!;

    expect(form.fields, hasLength(2));
    expect(form.fields.first.question, 'First?');
    expect((form.fields.last as QuestionChoiceField).multiple, isTrue);
  });

  test('the note of Codex belongs to its question and is found by its meta', () {
    final form = QuestionForm.parse(
      _params(
        <String, Object?>{
          'db': <String, Object?>{
            'type': 'string',
            'title': 'Which database?',
            'description': 'Database',
            '_meta': <String, Object?>{
              'codex': <String, Object?>{'isOther': true, 'isSecret': false},
            },
            'oneOf': <Object?>[
              <String, Object?>{'const': 'a', 'title': 'a'},
            ],
          },
          'db_note': <String, Object?>{
            'type': 'string',
            'title': 'Additional answer or note',
            '_meta': <String, Object?>{
              'codex': <String, Object?>{'questionId': 'db', 'role': 'user_note'},
            },
          },
          'token': <String, Object?>{
            'type': 'string',
            'title': 'Token?',
            '_meta': <String, Object?>{
              'codex': <String, Object?>{'isSecret': true},
            },
          },
        },
        required: <String>['db', 'token'],
      ),
    )!;

    expect((form.fields.first as QuestionChoiceField).noteKey, 'db_note');
    expect(form.fields.first.required, isTrue);
    expect(form.fields, hasLength(2));
    expect((form.fields.last as QuestionTextField).secret, isTrue);
    expect(form.secretKeys, <String>{'token'});
  });

  test('a form of an MCP server: text, number, yes or no, enum', () {
    final form = QuestionForm.parse(
      _params(<String, Object?>{
        'name': <String, Object?>{'type': 'string', 'default': 'cart'},
        'count': <String, Object?>{'type': 'integer', 'minimum': 1, 'maximum': 5},
        'price': <String, Object?>{'type': 'number'},
        'ok': <String, Object?>{'type': 'boolean', 'default': true},
        'env': <String, Object?>{
          'type': 'string',
          'enum': <Object?>['dev', 'prod'],
          'enumNames': <Object?>['Development', 'Production'],
        },
        'tags': <String, Object?>{
          'type': 'array',
          'items': <String, Object?>{
            'type': 'string',
            'enum': <Object?>['a', 'b'],
          },
        },
      }),
    )!;

    expect((form.fields[0] as QuestionTextField).initial, 'cart');
    expect(form.fields[0].title, 'name');
    final count = form.fields[1] as QuestionNumberField;
    expect(count.integer, isTrue);
    expect((count.minimum, count.maximum), (1, 5));
    expect((form.fields[2] as QuestionNumberField).integer, isFalse);
    expect((form.fields[3] as QuestionBooleanField).initial, isTrue);
    expect((form.fields[4] as QuestionChoiceField).options.last.title, 'Production');
    expect((form.fields[5] as QuestionChoiceField).multiple, isTrue);
  });

  test('what the app cannot show is no form', () {
    expect(QuestionForm.parse(_params(const <String, Object?>{}, mode: 'url')), isNull);
    expect(
      QuestionForm.parse(
        _params(<String, Object?>{
          'a': <String, Object?>{'type': 'object'},
        }),
      ),
      isNull,
    );
    expect(
      QuestionForm.parse(
        _params(<String, Object?>{
          'a': <String, Object?>{
            'type': 'array',
            'items': <String, Object?>{'type': 'number'},
          },
        }),
      ),
      isNull,
    );
    expect(QuestionForm.parse(const <String, Object?>{}), isNull);
  });

  test('a form without fields only asks to confirm its message', () {
    final form = QuestionForm.parse(_params(const <String, Object?>{}, message: 'Go on?'))!;
    expect(form.fields, isEmpty);
    expect(form.message, 'Go on?');
  });
}
