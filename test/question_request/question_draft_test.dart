import 'package:flutter_code_agent/_core/acp/question_form.dart';
import 'package:flutter_code_agent/question_request/widgets/controllers/question_draft.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> choice(List<String> values, {bool multiple = false}) {
  final options = <Object?>[
    for (final value in values) <String, Object?>{'const': value, 'title': value},
  ];
  return multiple
      ? <String, Object?>{
          'type': 'array',
          'items': <String, Object?>{'anyOf': options},
        }
      : <String, Object?>{'type': 'string', 'oneOf': options};
}

QuestionDraft draftOf(Map<String, Object?> properties, {List<String> required = const <String>[]}) {
  final draft = QuestionDraft(
    QuestionForm.parse(<String, Object?>{
      'mode': 'form',
      'message': 'm',
      'requestedSchema': <String, Object?>{
        'type': 'object',
        'properties': properties,
        'required': required,
      },
    })!,
  );
  addTearDown(draft.dispose);
  return draft;
}

const Map<String, Object?> text = <String, Object?>{'type': 'string'};

void main() {
  test('one answer: a new pick replaces the old one, nothing picked is no answer', () {
    final draft = draftOf(<String, Object?>{
      'q': choice(<String>['a', 'b']),
      'q_custom': text,
    });
    expect(draft.canAnswer, isFalse);
    draft
      ..pick('q', 0)
      ..pick('q', 1);
    expect(draft.content, <String, Object?>{'q': 'b'});
    expect(draft.canAnswer, isTrue);
  });

  test('own text takes the place of the pick, and a pick the place of the text', () {
    final draft = draftOf(<String, Object?>{
      'q': choice(<String>['a', 'b']),
      'q_custom': text,
    })..pick('q', 0);
    expect(draft.isOther('q'), isFalse);
    draft.setText('q_custom', ' my own ');
    expect(draft.isOther('q'), isTrue);
    expect(draft.content, <String, Object?>{'q_custom': 'my own'});

    draft.pick('q', 1);
    expect(draft.isOther('q'), isFalse);
    expect(draft.content, <String, Object?>{'q': 'b'});
    expect(draft.text('q_custom'), ' my own ');
  });

  test('several answers: picks toggle and the own text joins them', () {
    final draft = draftOf(<String, Object?>{
      'q': choice(<String>['a', 'b', 'c'], multiple: true),
      'q_custom': text,
    });
    for (final index in <int>[2, 0, 1, 1]) {
      draft.pick('q', index);
    }
    draft.setText('q_custom', 'd');
    expect(draft.content, <String, Object?>{
      'q': <String>['a', 'c'],
      'q_custom': 'd',
    });
  });

  test('required fields and numbers in their range decide whether it can be sent', () {
    final draft = draftOf(
      <String, Object?>{
        'name': text,
        'count': <String, Object?>{'type': 'integer', 'minimum': 1, 'maximum': 5},
        'price': <String, Object?>{'type': 'number'},
        'ok': <String, Object?>{'type': 'boolean'},
      },
      required: <String>['name'],
    );
    expect(draft.canAnswer, isFalse);
    draft.setText('name', 'x');
    expect(draft.canAnswer, isTrue);
    draft.setText('count', '7');
    expect(draft.problem('count'), QuestionProblem.number);
    expect(draft.canAnswer, isFalse);
    draft.setText('count', '1.5');
    expect(draft.canAnswer, isFalse);
    draft
      ..setText('count', '3')
      ..setText('price', '2,5')
      ..setFlag('ok', value: true);
    expect(draft.content, <String, Object?>{'name': 'x', 'count': 3, 'price': 2.5, 'ok': true});
  });

  test('a form that only asks to confirm can be sent', () {
    final draft = draftOf(const <String, Object?>{});
    expect(draft.canAnswer, isTrue);
    expect(draft.content, isEmpty);
  });

  test('the keys: arrows and digits pick in the current question, Enter goes on, then sends', () {
    final draft = draftOf(<String, Object?>{
      'one': choice(<String>['a', 'b']),
      'two': choice(<String>['x', 'y'], multiple: true),
    });
    expect(draft.current, 'one');
    expect(draft.move(1), isTrue);
    expect(draft.content, <String, Object?>{'one': 'a'});
    draft
      ..move(1)
      ..move(1);
    expect(draft.content, <String, Object?>{'one': 'a'});
    expect(draft.pickNumber(2), isTrue);
    expect(draft.pickNumber(3), isFalse);
    expect(draft.content, <String, Object?>{'one': 'b'});
    expect(draft.toggleHighlighted(), isFalse);

    expect(draft.advance(), QuestionStep.moved);
    expect(draft.current, 'two');
    // In a choice of several the arrows only move the highlight.
    draft
      ..move(1)
      ..move(1);
    expect(draft.highlighted, 1);
    expect(draft.content, <String, Object?>{'one': 'b'});
    expect(draft.toggleHighlighted(), isTrue);
    expect(draft.content, <String, Object?>{
      'one': 'b',
      'two': <String>['y'],
    });
    expect(draft.advance(), QuestionStep.ready);
  });

  test('Enter with nothing picked sends nothing', () {
    final draft = draftOf(<String, Object?>{
      'q': choice(<String>['a']),
    });
    expect(draft.advance(), QuestionStep.incomplete);
  });

  test('Enter comes back to a question that was jumped over, once', () {
    final draft = draftOf(<String, Object?>{
      'one': choice(<String>['a', 'b']),
      'two': choice(<String>['x', 'y']),
    })..pick('two', 1);
    expect(draft.advance(), QuestionStep.moved);
    expect(draft.current, 'one');
    // Enter without a pick leaves it open on purpose.
    expect(draft.advance(), QuestionStep.ready);
    expect(draft.content, <String, Object?>{'two': 'y'});
  });

  test('Enter through a form with nothing answered goes round, it is not stuck at the end', () {
    final draft = draftOf(<String, Object?>{
      'one': choice(<String>['a']),
      'two': choice(<String>['x']),
    });
    expect(draft.advance(), QuestionStep.moved);
    expect(draft.current, 'two');
    expect(draft.advance(), QuestionStep.moved);
    expect(draft.current, 'one');
  });

  test('Enter in a text goes on from its own question', () {
    final draft = draftOf(<String, Object?>{
      'one': choice(<String>['a'], multiple: true),
      'two': choice(<String>['x'], multiple: true),
      'two_custom': text,
      'name': text,
    })..setText('two_custom', 'z');
    expect(draft.advance(from: 'two'), QuestionStep.moved);
    expect(draft.current, 'one');

    // A text beside the questions passes none of them.
    final other = draftOf(<String, Object?>{
      'one': choice(<String>['a']),
      'name': text,
    })..setText('name', 'n');
    expect(other.advance(from: 'name'), QuestionStep.moved);
    expect(other.advance(), QuestionStep.ready);
  });

  test('the limits of the form hold the answer back', () {
    final draft = draftOf(<String, Object?>{
      'name': <String, Object?>{'type': 'string', 'minLength': 2, 'maxLength': 4},
      'code': <String, Object?>{'type': 'string', 'pattern': r'^[a-z]+$'},
      'day': <String, Object?>{'type': 'string', 'format': 'date'},
      'at': <String, Object?>{'type': 'string', 'format': 'date-time'},
      'mail': <String, Object?>{'type': 'string', 'format': 'email'},
      'link': <String, Object?>{'type': 'string', 'format': 'uri'},
      'tags': <String, Object?>{
        ...choice(<String>['a', 'b', 'c'], multiple: true),
        'minItems': 2,
        'maxItems': 2,
      },
    });
    for (final (key, wrong, problem, right) in <(String, String, QuestionProblem, String)>[
      ('name', 'a', QuestionProblem.tooShort, 'ab'),
      ('name', 'abcde', QuestionProblem.tooLong, '😀😀😀😀'),
      ('code', 'A1', QuestionProblem.format, 'abc'),
      ('day', '2026-02-31', QuestionProblem.format, '2026-02-28'),
      ('at', '2026-02-28', QuestionProblem.format, '2026-02-28T10:00:00Z'),
      ('mail', 'me', QuestionProblem.format, 'me@example.com'),
      ('link', 'example', QuestionProblem.format, 'https://example.com'),
    ]) {
      draft.setText(key, wrong);
      expect(draft.problem(key), problem, reason: wrong);
      expect(draft.canAnswer, isFalse, reason: wrong);
      expect(draft.advance(from: key), QuestionStep.incomplete, reason: wrong);
      draft.setText(key, right);
      expect(draft.problem(key), isNull, reason: right);
      expect(draft.canAnswer, isTrue, reason: right);
    }
    draft.pick('tags', 0);
    expect(draft.problem('tags'), QuestionProblem.tooFew);
    draft.pick('tags', 1);
    expect(draft.problem('tags'), isNull);
    draft.pick('tags', 2);
    expect(draft.problem('tags'), QuestionProblem.tooMany);
    expect(draft.canAnswer, isFalse);
  });

  test('a pattern the app cannot read limits nothing', () {
    final draft = draftOf(<String, Object?>{
      'q': <String, Object?>{'type': 'string', 'pattern': '('},
    })..setText('q', 'x');
    expect(draft.canAnswer, isTrue);
  });

  test('a form without a choice leaves the keys alone', () {
    final draft = draftOf(<String, Object?>{'name': text});
    expect(draft.current, isNull);
    expect(draft.move(1), isFalse);
    expect(draft.pickNumber(1), isFalse);
  });
}
