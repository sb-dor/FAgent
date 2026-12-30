import 'package:flutter_code_agent/_core/acp/question_form.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/question_request/widgets/controllers/question_draft.dart';
import 'package:flutter_code_agent/question_request/widgets/question_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

QuestionItem _item(
  Map<String, Object?> properties, {
  QuestionState state = QuestionState.pending,
  Map<String, Object?> answers = const <String, Object?>{},
}) => QuestionItem(
  0,
  requestId: 'r',
  form: QuestionForm.parse(<String, Object?>{
    'mode': 'form',
    'message': 'The server needs settings',
    'requestedSchema': <String, Object?>{'type': 'object', 'properties': properties},
  })!,
  state: state,
  answers: answers,
);

const Map<String, Object?> _mcpForm = <String, Object?>{
  'name': <String, Object?>{'type': 'string', 'title': 'Name'},
  'port': <String, Object?>{'type': 'integer', 'title': 'Port', 'minimum': 1, 'maximum': 9},
  'secure': <String, Object?>{'type': 'boolean', 'title': 'Secure'},
  'mode': <String, Object?>{
    'type': 'string',
    'title': 'Mode',
    'enum': <Object?>['fast', 'safe'],
  },
};

void main() {
  testWidgets('the form of an MCP server: text, number, switch and choice', (tester) async {
    useDesktopView(tester);
    final item = _item(_mcpForm);
    final draft = QuestionDraft(item.form);
    addTearDown(draft.dispose);
    final answers = <Map<String, Object?>>[];
    await tester.pumpWidget(
      testApp(
        SingleChildScrollView(
          child: QuestionCard(
            item: item,
            actions: QuestionActions(
              draftOf: (_) => draft,
              onAccept: (_, _) {},
              onAnswer: (_) => answers.add(draft.content),
              onSkip: (_) {},
            ),
          ),
        ),
      ),
    );

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'local');
    await tester.enterText(fields.at(1), '12');
    await tester.pump();
    expect(find.text('Not a number that fits here'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);

    await tester.enterText(fields.at(1), '8');
    await tester.tap(find.byType(Switch));
    await tester.tap(find.text('safe'));
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    expect(answers.single, <String, Object?>{
      'name': 'local',
      'port': 8,
      'secure': true,
      'mode': 'safe',
    });
    expect(find.text('Esc'), findsNothing);
  });

  testWidgets('an answered card shows the answers and no buttons', (tester) async {
    await tester.pumpWidget(
      testApp(
        QuestionCard(
          item: _item(
            _mcpForm,
            state: QuestionState.answered,
            answers: const <String, Object?>{'name': 'local', 'secure': false, 'mode': 'fast'},
          ),
        ),
      ),
    );
    expect(find.textContaining('local'), findsOneWidget);
    expect(find.textContaining('No'), findsOneWidget);
    expect(find.textContaining('fast'), findsOneWidget);
    expect(find.textContaining('Port'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('a question that ended without an answer says how', (tester) async {
    for (final (state, text) in <(QuestionState, String)>[
      (QuestionState.skipped, 'Skipped: the agent went on without an answer'),
      (QuestionState.unsupported, 'Flarness cannot show this form, so it was declined'),
    ]) {
      await tester.pumpWidget(testApp(QuestionCard(item: _item(_mcpForm, state: state))));
      await tester.pump();
      expect(find.text(text), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    }
  });
}
