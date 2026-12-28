import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/permission_broker.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/question_request/widgets/question_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

Map<String, Object?> _options(List<String> values) => <String, Object?>{
  'oneOf': <Object?>[
    for (final value in values)
      <String, Object?>{
        'const': value,
        'title': value,
        '_meta': <String, Object?>{
          '_claude/askUserQuestionOption': <String, Object?>{'preview': 'sketch of $value'},
        },
      },
  ],
};

final Map<String, Object?> _one = <String, Object?>{
  'question_0': <String, Object?>{
    'type': 'string',
    ..._options(<String>['drift', 'prefs']),
  },
  'question_0_custom': <String, Object?>{'type': 'string', 'title': 'Other'},
};

final Map<String, Object?> _two = <String, Object?>{
  'question_0': <String, Object?>{
    'type': 'string',
    'description': 'First?',
    ..._options(<String>['a', 'b']),
  },
  'question_1': <String, Object?>{
    'type': 'array',
    'description': 'Second?',
    'items': <String, Object?>{
      'anyOf': _options(<String>['x', 'y'])['oneOf'],
    },
  },
};

void main() {
  late Dependencies dependencies;

  setUp(() {
    dependencies = testDependencies();
    addTearDown(dependencies.database.close);
  });

  /// Shows a chat with questions waiting and returns what the user decided on each.
  Future<List<PermissionDecision?>> pumpQuestions(
    WidgetTester tester,
    List<Map<String, Object?>> forms,
  ) async {
    useDesktopView(tester);
    final database = dependencies.database;
    late final int projectId;
    late final int sessionId;
    await tester.runAsync(() async {
      projectId = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      sessionId = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));
    });
    await tester.pumpWidget(
      testApp(
        dependencies: dependencies,
        ChatConfigWidget(
          sessionId: sessionId,
          project: Project(id: projectId, path: '/tmp', name: 'p', isFlutter: false),
        ),
      ),
    );
    final decisions = List<PermissionDecision?>.filled(forms.length, null);
    await tester.runAsync(() async {
      final live = await dependencies.agentHub.session(sessionId);
      for (final (index, properties) in forms.indexed) {
        dependencies.agentHub.permissions
            .wait('claude#1#$index', sessionId: sessionId)
            .then((decision) => decisions[index] = decision)
            .ignore();
        await live.store.addDurable(
          SessionEventOrigin.agent,
          SessionEventKind.questionRequest,
          <String, Object?>{
            'requestId': 'claude#1#$index',
            'params': <String, Object?>{
              'mode': 'form',
              'message': 'Question $index',
              'requestedSchema': <String, Object?>{'type': 'object', 'properties': properties},
            },
          },
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Question 0'), findsOneWidget);
    return decisions;
  }

  Finder composer() => find.byWidgetPredicate(
    (w) =>
        w is TextField &&
        w.focusNode ==
            find
                .byType(ChatConfigWidget)
                .evaluate()
                .map((e) => ((e as StatefulElement).state as ChatConfigWidgetState).composerFocus)
                .single,
  );

  Future<void> press(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
    for (final key in keys) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }

  Matcher answered(Map<String, Object?> content) =>
      isA<QuestionAnswered>().having((d) => d.content, 'content', content);

  testWidgets('a digit picks, shows the sketch, and Enter answers', (tester) async {
    final decisions = await pumpQuestions(tester, <Map<String, Object?>>[_one]);
    await tester.tap(composer());

    await press(tester, <LogicalKeyboardKey>[LogicalKeyboardKey.enter]);
    expect(decisions.single, isNull);

    await press(tester, <LogicalKeyboardKey>[LogicalKeyboardKey.digit2]);
    expect(find.text('sketch of prefs'), findsOneWidget);
    expect(find.text('sketch of drift'), findsNothing);
    expect(tester.widget<TextField>(composer()).controller!.text, isEmpty);

    await press(tester, <LogicalKeyboardKey>[LogicalKeyboardKey.enter]);
    expect(decisions.single, answered(<String, Object?>{'question_0': 'prefs'}));
  });

  testWidgets('two questions are answered one after the other from the keyboard', (tester) async {
    final decisions = await pumpQuestions(tester, <Map<String, Object?>>[_two]);
    await tester.tap(composer());

    await press(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.enter,
    ]);
    expect(decisions.single, isNull);
    await press(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.enter,
    ]);
    expect(
      decisions.single,
      answered(<String, Object?>{
        'question_0': 'a',
        'question_1': <String>['x', 'y'],
      }),
    );
  });

  testWidgets('a held digit toggles once and types nothing', (tester) async {
    final decisions = await pumpQuestions(tester, <Map<String, Object?>>[
      <String, Object?>{'q': _two['question_1']},
    ]);
    await tester.tap(composer());
    await tester.sendKeyDownEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.digit1);
    await press(tester, <LogicalKeyboardKey>[LogicalKeyboardKey.enter]);

    expect(
      decisions.single,
      answered(<String, Object?>{
        'q': <String>['x'],
      }),
    );
  });

  testWidgets('Esc skips; a draft keeps the keys in the composer', (tester) async {
    final decisions = await pumpQuestions(tester, <Map<String, Object?>>[_one]);
    await tester.enterText(composer(), 'wait');
    await press(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.escape,
    ]);
    expect(decisions.single, isNull);
    expect(find.textContaining('sketch of'), findsNothing);

    await tester.enterText(composer(), '');
    await press(tester, <LogicalKeyboardKey>[LogicalKeyboardKey.escape]);
    expect(decisions.single, isA<QuestionSkipped>());
  });

  testWidgets('a click on an option leaves the keyboard in the composer', (tester) async {
    final decisions = await pumpQuestions(tester, <Map<String, Object?>>[_one]);
    final answer = find.widgetWithText(FilledButton, 'Answer');
    expect(tester.widget<FilledButton>(answer).onPressed, isNull);

    await tester.tap(find.text('drift'));
    await tester.pump();
    expect(tester.widget<TextField>(composer()).focusNode!.hasFocus, isTrue);
    await tester.tap(answer);
    await press(tester, const <LogicalKeyboardKey>[]);

    expect(decisions.single, answered(<String, Object?>{'question_0': 'drift'}));
  });

  testWidgets('an own answer is typed in the card and sent with Enter', (tester) async {
    final decisions = await pumpQuestions(tester, <Map<String, Object?>>[_one]);
    final own = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'Your own answer',
    );
    await tester.enterText(own, 'sqlite');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await press(tester, const <LogicalKeyboardKey>[]);

    expect(decisions.single, answered(<String, Object?>{'question_0_custom': 'sqlite'}));
  });

  final own = find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.hintText == 'Your own answer',
  );
  final ownThenPick = <String, Object?>{..._one, 'question_1': _two['question_1']};

  testWidgets('after an own answer the keys work in the next question', (tester) async {
    final decisions = await pumpQuestions(tester, <Map<String, Object?>>[ownThenPick]);
    await tester.enterText(own, 'sqlite');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await press(tester, const <LogicalKeyboardKey>[]);
    expect(decisions.single, isNull);
    expect(tester.widget<TextField>(composer()).focusNode!.hasFocus, isTrue);

    await press(tester, <LogicalKeyboardKey>[LogicalKeyboardKey.digit2, LogicalKeyboardKey.enter]);
    expect(
      decisions.single,
      answered(<String, Object?>{
        'question_0_custom': 'sqlite',
        'question_1': <String>['y'],
      }),
    );
  });

  testWidgets('an own answer does not lead into a draft, or to another request', (tester) async {
    await pumpQuestions(tester, <Map<String, Object?>>[ownThenPick]);
    await tester.enterText(composer(), 'a draft');
    await tester.enterText(own, 'sqlite');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await press(tester, const <LogicalKeyboardKey>[]);
    expect(tester.widget<TextField>(composer()).focusNode!.hasFocus, isFalse);
    expect(tester.widget<TextField>(own).focusNode!.hasFocus, isFalse);
  });

  testWidgets('the answer is forgotten once its question is closed', (tester) async {
    await pumpQuestions(tester, <Map<String, Object?>>[_one]);
    final chat = tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget));
    final item = tester.widget<QuestionCard>(find.byType(QuestionCard)).item;
    final draft = chat.questionDraft(item)..setText('question_0_custom', 'token');
    await tester.pump();
    expect(chat.questionDraft(item), same(draft));

    await tester.runAsync(() async {
      final live = await dependencies.agentHub.session(chat.sessionId);
      dependencies.agentHub.skipQuestion(chat.sessionId, item.requestId);
      await live.store.addDurable(
        SessionEventOrigin.app,
        SessionEventKind.questionResolution,
        <String, Object?>{'requestId': item.requestId, 'outcome': 'skipped'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump(const Duration(milliseconds: 100));
    expect(chat.questionDraft(item), isNot(same(draft)));
  });

  testWidgets('of two waiting requests the keys answer the latest', (tester) async {
    final decisions = await pumpQuestions(tester, <Map<String, Object?>>[_one, _one]);
    expect(find.text('Esc'), findsOneWidget);
    await tester.tap(composer());
    await press(tester, <LogicalKeyboardKey>[LogicalKeyboardKey.digit1, LogicalKeyboardKey.enter]);

    expect(decisions, <Matcher>[
      isNull,
      answered(<String, Object?>{'question_0': 'drift'}),
    ]);
  });
}
