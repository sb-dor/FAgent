import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/constant/chat_constants.dart';
import 'package:flutter_code_agent/_core/widget/preview_badge.dart';
import 'package:flutter_code_agent/prompt_sending/models/run_mentions.dart';
import 'package:flutter_code_agent/prompt_sending/models/slash_command.dart';
import 'package:flutter_code_agent/prompt_sending/widgets/command_suggestions.dart';
import 'package:flutter_code_agent/prompt_sending/widgets/mention_suggestions.dart';
import 'package:flutter_code_agent/prompt_sending/widgets/prompt_composer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  late TextEditingController text;
  late FocusNode focus;

  setUp(() {
    text = TextEditingController();
    focus = FocusNode();
  });

  tearDown(() {
    text.dispose();
    focus.dispose();
  });

  Widget composer({
    required bool canSend,
    required bool canStop,
    bool stopping = false,
    bool busy = false,
    VoidCallback? onQueue,
    VoidCallback? onSend,
    VoidCallback? onStop,
    List<String>? mentionFiles,
    VoidCallback? onMentionStart,
    List<Widget> toolbar = const <Widget>[],
    VoidCallback? onCycleMode,
    List<SlashCommand> commands = const <SlashCommand>[],
    VoidCallback? onAcceptPending,
    VoidCallback? onRejectPending,
    RunMentions? runContext,
    ValueChanged<String>? onAppCommand,
    String? suggestion,
    List<String> history = const <String>[],
    bool Function(KeyEvent event)? onPendingKey,
    ValueChanged<String>? onCommand,
    List<String>? earlier,
    VoidCallback? onSearchEarlier,
  }) => testApp(
    PromptComposer(
      controller: text,
      focusNode: focus,
      canSend: canSend,
      canStop: canStop,
      stopping: stopping,
      busy: busy,
      onQueue: onQueue,
      onSend: onSend ?? () {},
      onStop: onStop ?? () {},
      mentionFiles: mentionFiles,
      onMentionStart: onMentionStart,
      toolbar: toolbar,
      onCycleMode: onCycleMode,
      commands: commands,
      onAcceptPending: onAcceptPending,
      onRejectPending: onRejectPending,
      runContext: runContext,
      onAppCommand: onAppCommand,
      suggestion: suggestion,
      history: () => history,
      onPendingKey: onPendingKey,
      onCommand: onCommand,
      earlierMessages: earlier,
      onSearchEarlier: onSearchEarlier,
    ),
  );

  group('⌃R', () {
    Future<void> pressR(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pump();
    }

    const earlier = <String>['fix the login', 'run the tests', '/review the login page'];

    testWidgets('finds a message sent before and puts it into the field', (tester) async {
      var asked = 0;
      final sent = <String>[];
      Widget app({List<String>? earlier}) => composer(
        canSend: true,
        canStop: false,
        earlier: earlier,
        onSearchEarlier: () => asked++,
        onSend: () => sent.add(text.text),
        mentionFiles: const <String>[],
      );
      await tester.pumpWidget(app());
      await pressR(tester);
      expect(asked, 1);
      expect(find.text('Sent before'), findsOneWidget);
      expect(find.text('Nothing found'), findsNothing);

      await tester.pumpWidget(app(earlier: earlier));
      for (final message in earlier) {
        expect(find.text(message), findsOneWidget);
      }
      await tester.enterText(find.byType(TextField), 'login');
      await tester.pump();
      expect(find.text('run the tests'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(text.text, '/review the login page');
      expect(text.selection, const TextSelection.collapsed(offset: 22));
      // A message brought back is whole: no list of commands.
      expect(find.byType(ListTile), findsNothing);
      expect(sent, isEmpty);
    });

    testWidgets('leaves the field as it is when it is closed or finds nothing', (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          earlier: earlier,
          onSearchEarlier: () {},
          onSend: () => sent.add(text.text),
        ),
      );
      await tester.enterText(find.byType(TextField), 'nothing like it');
      await pressR(tester);
      expect(find.text('Nothing found'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(sent, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('Sent before'), findsNothing);
      expect(text.text, 'nothing like it');

      await pressR(tester);
      await pressR(tester);
      expect(find.text('Sent before'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(sent, <String>['nothing like it']);
    });

    testWidgets('a click takes a message; one that begins with ! is no command', (tester) async {
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          earlier: const <String>['!important: read this'],
          onSearchEarlier: () {},
          onCommand: (_) {},
        ),
      );
      await tester.tap(find.byType(TextField));
      await pressR(tester);
      await tester.tap(find.text('!important: read this'));
      await tester.pump();
      expect(text.text, ' !important: read this');
      expect(focus.hasFocus, isTrue);
    });

    testWidgets('does nothing without a way to look', (tester) async {
      await tester.pumpWidget(composer(canSend: true, canStop: false));
      await pressR(tester);
      expect(find.text('Sent before'), findsNothing);
    });
  });

  group('a command', () {
    testWidgets('Enter runs it, also while the agent works', (tester) async {
      final ran = <String>[];
      var sent = 0;
      Widget field({required bool busy}) => composer(
        canSend: !busy,
        canStop: busy,
        busy: busy,
        onSend: () => sent++,
        onQueue: () => sent++,
        onCommand: ran.add,
      );
      await tester.pumpWidget(field(busy: false));
      await tester.enterText(find.byType(TextField), '!git status');
      await tester.pump();
      expect(find.text('↵ Run'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(ran, <String>['git status']);
      await tester.tap(find.byTooltip('Run the command'));
      expect(ran, hasLength(2));

      await tester.pumpWidget(field(busy: true));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
      expect(ran, hasLength(4));
      expect(sent, 0);
    });

    testWidgets('! alone does nothing; two lines are a message', (tester) async {
      final ran = <String>[];
      var sent = 0;
      await tester.pumpWidget(
        composer(canSend: true, canStop: false, onSend: () => sent++, onCommand: ran.add),
      );
      await tester.enterText(find.byType(TextField), '!');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect((ran.length, sent), (0, 0));

      await tester.enterText(find.byType(TextField), '!ls\nand more');
      await tester.pump();
      expect(find.text('↵ Run'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect((ran.length, sent), (0, 1));
    });

    testWidgets('its @ is not a mention', (tester) async {
      final ran = <String>[];
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          mentionFiles: const <String>['types/node.dart'],
          onCommand: ran.add,
        ),
      );
      await tester.enterText(find.byType(TextField), '!npm i @types/node');
      await tester.pump();
      expect(find.byType(MentionSuggestions), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(ran, <String>['npm i @types/node']);
    });

    testWidgets('neither a suggestion of the agent nor an old message becomes one', (tester) async {
      final ran = <String>[];
      var sent = 0;
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          suggestion: '!rm -rf .',
          history: const <String>['!old'],
          onSend: () => sent++,
          onCommand: ran.add,
        ),
      );
      await tester.showKeyboard(find.byType(TextField));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(text.text.trim(), '!rm -rf .');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      text.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      expect(text.text.trim(), '!old');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect((ran.length, sent), (0, 2));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      expect(text.text, '');
    });
  });

  testWidgets('Enter sends, Shift+Enter does not', (tester) async {
    var sent = 0;
    await tester.pumpWidget(composer(canSend: true, canStop: false, onSend: () => sent++));
    await tester.enterText(find.byType(TextField), 'hello');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(sent, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, 1);
  });

  group('pending permission', () {
    testWidgets('with an empty composer Enter allows and Escape rejects', (tester) async {
      var accepted = 0;
      var rejected = 0;
      var sent = 0;
      await tester.pumpWidget(
        composer(
          canSend: false,
          canStop: true,
          onSend: () => sent++,
          onAcceptPending: () => accepted++,
          onRejectPending: () => rejected++,
        ),
      );
      await tester.tap(find.byType(TextField));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect((accepted, rejected, sent), (1, 0, 0));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect((accepted, rejected, sent), (1, 1, 0));
    });

    testWidgets('with a draft in the composer Enter and Escape do not answer', (tester) async {
      var accepted = 0;
      var rejected = 0;
      var sent = 0;
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          onSend: () => sent++,
          onAcceptPending: () => accepted++,
          onRejectPending: () => rejected++,
        ),
      );
      await tester.enterText(find.byType(TextField), 'wait, first');

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);

      expect((accepted, rejected), (0, 0));
      expect(sent, 1);
    });

    testWidgets('Shift+Enter does not allow', (tester) async {
      var accepted = 0;
      await tester.pumpWidget(
        composer(canSend: false, canStop: true, onAcceptPending: () => accepted++),
      );
      await tester.tap(find.byType(TextField));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

      expect(accepted, 0);
    });

    testWidgets('Command+Enter, Alt+Enter and Control+Enter do not allow', (tester) async {
      var accepted = 0;
      await tester.pumpWidget(
        composer(canSend: false, canStop: true, onAcceptPending: () => accepted++),
      );
      await tester.tap(find.byType(TextField));

      for (final modifier in <LogicalKeyboardKey>[
        LogicalKeyboardKey.metaLeft,
        LogicalKeyboardKey.altLeft,
        LogicalKeyboardKey.controlLeft,
      ]) {
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(modifier);
      }

      expect(accepted, 0);
    });

    testWidgets('Command+Escape does not reject', (tester) async {
      var rejected = 0;
      await tester.pumpWidget(
        composer(canSend: false, canStop: true, onRejectPending: () => rejected++),
      );
      await tester.tap(find.byType(TextField));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);

      expect(rejected, 0);
    });

    testWidgets('an open suggestion list takes Escape and Enter first', (tester) async {
      var accepted = 0;
      var rejected = 0;
      await tester.pumpWidget(
        composer(
          canSend: false,
          canStop: true,
          mentionFiles: const <String>['lib/main.dart'],
          onAcceptPending: () => accepted++,
          onRejectPending: () => rejected++,
        ),
      );
      await tester.enterText(find.byType(TextField), '@');
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(rejected, 0);

      // The list is closed and the field holds a draft: still nothing is answered.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect((accepted, rejected), (0, 0));
    });

    testWidgets('without a pending request Enter and Escape behave as before', (tester) async {
      var sent = 0;
      await tester.pumpWidget(composer(canSend: true, canStop: false, onSend: () => sent++));
      await tester.tap(find.byType(TextField));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);

      expect(sent, 1);
    });
  });

  testWidgets('the send button is off for empty text or a busy chat', (tester) async {
    await tester.pumpWidget(composer(canSend: true, canStop: false));
    expect(tester.widget<IconButton>(find.byType(IconButton)).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pump();
    expect(tester.widget<IconButton>(find.byType(IconButton)).onPressed, isNotNull);

    await tester.pumpWidget(composer(canSend: false, canStop: false));
    expect(tester.widget<IconButton>(find.byType(IconButton)).onPressed, isNull);
  });

  testWidgets('during a turn the button stops it', (tester) async {
    var stopped = false;
    await tester.pumpWidget(composer(canSend: false, canStop: true, onStop: () => stopped = true));
    await tester.tap(find.byTooltip('Stop'));
    expect(stopped, isTrue);
  });

  testWidgets('while the turn stops the button spins and cannot be pressed', (tester) async {
    var stopped = 0;
    await tester.pumpWidget(
      composer(canSend: false, canStop: false, stopping: true, onStop: () => stopped++),
    );

    final button = find.byTooltip('Stopping…');
    expect(button, findsOneWidget);
    expect(
      find.descendant(of: button, matching: find.byType(CircularProgressIndicator)),
      findsOneWidget,
    );
    expect(tester.widget<IconButton>(find.byType(IconButton)).onPressed, isNull);
    await tester.tap(button);
    expect(stopped, 0);
    expect(find.byTooltip('Send'), findsNothing);
  });

  testWidgets('the toolbar sits under the text field next to the send button', (tester) async {
    await tester.pumpWidget(
      composer(canSend: true, canStop: false, toolbar: const <Widget>[Text('chips')]),
    );

    final field = tester.getRect(find.byType(TextField));
    final chips = tester.getRect(find.text('chips'));
    final send = tester.getRect(find.byType(IconButton));
    expect(chips.top, greaterThanOrEqualTo(field.bottom));
    expect(chips.left, lessThan(send.left));
    expect(send.top, greaterThanOrEqualTo(field.bottom));
  });

  testWidgets('the composer is the chat column: 720 px wide and centred', (tester) async {
    useDesktopView(tester);
    await tester.pumpWidget(composer(canSend: true, canStop: false));

    final box = tester.getRect(
      find.ancestor(of: find.byType(TextField), matching: find.byType(DecoratedBox)).last,
    );
    expect(box.width, kChatColumnWidth);
    expect(box.center.dx, 640);
  });

  testWidgets('the hint mentions files and commands', (tester) async {
    await tester.pumpWidget(composer(canSend: true, canStop: false));
    expect(find.text('Ask the agent… @ file · / command · ! shell'), findsOneWidget);
  });

  group('the queue', () {
    Future<void> commandEnter(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    }

    testWidgets('⌘↵ while busy queues and plain Enter does nothing', (tester) async {
      var queued = 0;
      var sent = 0;
      await tester.pumpWidget(
        composer(
          canSend: false,
          canStop: true,
          busy: true,
          onQueue: () => queued++,
          onSend: () => sent++,
        ),
      );
      await tester.enterText(find.byType(TextField), 'next');

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect((queued, sent), (0, 0));
      expect(text.text, 'next');

      await commandEnter(tester);
      expect((queued, sent), (1, 0));
    });

    testWidgets('⌘↵ with an empty or blank field queues nothing', (tester) async {
      var queued = 0;
      await tester.pumpWidget(
        composer(canSend: false, canStop: true, busy: true, onQueue: () => queued++),
      );
      await tester.tap(find.byType(TextField));

      await commandEnter(tester);
      await tester.enterText(find.byType(TextField), '   ');
      await commandEnter(tester);

      expect(queued, 0);
    });

    testWidgets('⌘↵ when idle sends', (tester) async {
      var queued = 0;
      var sent = 0;
      await tester.pumpWidget(
        composer(canSend: true, canStop: false, onQueue: () => queued++, onSend: () => sent++),
      );
      await tester.enterText(find.byType(TextField), 'hello');

      await commandEnter(tester);

      expect((queued, sent), (0, 1));
    });

    testWidgets('⌘↵ during awaitingPermission queues and does not accept the permission', (
      tester,
    ) async {
      var queued = 0;
      var accepted = 0;
      await tester.pumpWidget(
        composer(
          canSend: false,
          canStop: true,
          busy: true,
          onQueue: () => queued++,
          onAcceptPending: () => accepted++,
        ),
      );
      await tester.tap(find.byType(TextField));

      // An empty field: ⌘↵ neither answers nor queues.
      await commandEnter(tester);
      expect((queued, accepted), (0, 0));

      await tester.enterText(find.byType(TextField), 'and then this');
      await commandEnter(tester);
      expect((queued, accepted), (1, 0));
    });

    testWidgets('the hint shows only while busy with text', (tester) async {
      await tester.pumpWidget(composer(canSend: true, canStop: false));
      await tester.enterText(find.byType(TextField), 'hello');
      await tester.pump();
      expect(find.text('⌘↵ Queue'), findsNothing);

      await tester.pumpWidget(composer(canSend: false, canStop: true, busy: true));
      await tester.pump();
      expect(find.text('⌘↵ Queue'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  ');
      await tester.pump();
      expect(find.text('⌘↵ Queue'), findsNothing);
    });

    testWidgets('the busy placeholder', (tester) async {
      await tester.pumpWidget(composer(canSend: false, canStop: true, busy: true));
      expect(find.text('The agent is working — ⌘↵ queues your message'), findsOneWidget);
      expect(find.text('Ask the agent… @ file · / command · ! shell'), findsNothing);

      await tester.pumpWidget(composer(canSend: true, canStop: false));
      expect(find.text('The agent is working — ⌘↵ queues your message'), findsNothing);
    });

    testWidgets('the Russian hint and placeholder', (tester) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('ru'),
          PromptComposer(
            controller: text,
            focusNode: focus,
            canSend: false,
            canStop: true,
            busy: true,
            onQueue: () {},
            onSend: () {},
            onStop: () {},
          ),
        ),
      );
      expect(find.text('Агент работает — ⌘↵ поставит сообщение в очередь'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'дальше');
      await tester.pump();
      expect(find.text('⌘↵ В очередь'), findsOneWidget);
    });
  });

  group('the suggested message', () {
    testWidgets('shows in the empty field; Tab takes it and sends nothing', (tester) async {
      var sent = 0;
      await tester.pumpWidget(
        composer(canSend: true, canStop: false, suggestion: 'run the tests', onSend: () => sent++),
      );
      expect(find.text('run the tests'), findsOneWidget);
      expect(find.text('Tab to use it'), findsOneWidget);
      expect(find.text('Ask the agent… @ file · / command · ! shell'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(text.text, 'run the tests');
      expect(text.selection, const TextSelection.collapsed(offset: 13));
      expect(focus.hasFocus, isTrue);
      expect(find.text('Tab to use it'), findsNothing);
      expect(sent, 0);
    });

    testWidgets('Tab leaves a typed text alone', (tester) async {
      await tester.pumpWidget(composer(canSend: true, canStop: false, suggestion: 'run the tests'));
      await tester.enterText(find.byType(TextField), 'fix');
      await tester.pump();
      expect(find.text('Tab to use it'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(text.text, 'fix');
    });

    testWidgets('Shift+Tab still cycles the mode', (tester) async {
      var cycled = 0;
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          suggestion: 'run the tests',
          onCycleMode: () => cycled++,
        ),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(cycled, 1);
      expect(text.text, isEmpty);
    });

    testWidgets('while the agent works the field says so instead', (tester) async {
      await tester.pumpWidget(
        composer(canSend: false, canStop: true, busy: true, suggestion: 'run the tests'),
      );
      expect(find.text('run the tests'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(text.text, isEmpty);
    });
  });

  group('Shift+Tab', () {
    Future<void> shiftTab(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }

    testWidgets('cycles the mode and keeps the focus in the field', (tester) async {
      var cycled = 0;
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          onCycleMode: () => cycled++,
          toolbar: <Widget>[TextButton(onPressed: () {}, child: const Text('chip'))],
        ),
      );
      await tester.enterText(find.byType(TextField), 'hello');

      await shiftTab(tester);

      expect(cycled, 1);
      expect(focus.hasFocus, isTrue);
      expect(text.text, 'hello');
    });

    testWidgets('without a mode to cycle it is consumed: the focus stays in the field', (
      tester,
    ) async {
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          toolbar: <Widget>[TextButton(onPressed: () {}, child: const Text('chip'))],
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(focus.hasFocus, isTrue);

      await shiftTab(tester);

      expect(focus.hasFocus, isTrue);
      expect(text.text, isEmpty);
    });

    testWidgets('a plain Tab does not cycle the mode', (tester) async {
      var cycled = 0;
      await tester.pumpWidget(composer(canSend: true, canStop: false, onCycleMode: () => cycled++));
      await tester.enterText(find.byType(TextField), 'hello');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(cycled, 0);
    });

    testWidgets('inside the file list Tab still inserts the file', (tester) async {
      await tester.pumpWidget(
        composer(canSend: true, canStop: false, mentionFiles: const <String>['pubspec.yaml']),
      );
      await tester.enterText(find.byType(TextField), '@pub');
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);

      expect(text.text, '@pubspec.yaml ');
    });

    testWidgets('inside the file list Shift+Tab inserts nothing and cycles nothing', (
      tester,
    ) async {
      var cycled = 0;
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          onCycleMode: () => cycled++,
          mentionFiles: const <String>['pubspec.yaml'],
        ),
      );
      await tester.enterText(find.byType(TextField), '@pub');
      await tester.pump();

      await shiftTab(tester);

      expect(cycled, 0);
      expect(text.text, '@pub');
      expect(find.text('pubspec.yaml'), findsOneWidget);
      expect(focus.hasFocus, isTrue);
    });
  });

  group('@ mentions', () {
    const files = <String>[
      'lib/main.dart',
      'lib/src/app.dart',
      'pubspec.yaml',
      'test/app_test.dart',
    ];

    testWidgets('typing @ suggests files, arrows choose and Enter inserts', (tester) async {
      var started = 0;
      var sent = 0;
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          onSend: () => sent++,
          mentionFiles: files,
          onMentionStart: () => started++,
        ),
      );
      await tester.enterText(find.byType(TextField), 'look at @app');
      await tester.pump();

      expect(started, 1);
      expect(find.text('app.dart'), findsOneWidget);
      expect(find.text('app_test.dart'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(sent, 0);
      expect(text.text, 'look at @test/app_test.dart ');
      expect(find.text('app.dart'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(sent, 1);
    });

    testWidgets('Escape closes the list and Enter sends again', (tester) async {
      var sent = 0;
      await tester.pumpWidget(
        composer(canSend: true, canStop: false, onSend: () => sent++, mentionFiles: files),
      );
      await tester.enterText(find.byType(TextField), '@pub');
      await tester.pump();
      expect(find.text('pubspec.yaml'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('pubspec.yaml'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(sent, 1);
    });

    testWidgets('suggestions appear when the file list arrives', (tester) async {
      await tester.pumpWidget(
        composer(canSend: true, canStop: false, mentionFiles: const <String>[]),
      );
      await tester.enterText(find.byType(TextField), '@main');
      await tester.pump();
      expect(find.text('main.dart'), findsNothing);

      await tester.pumpWidget(composer(canSend: true, canStop: false, mentionFiles: files));
      expect(find.text('main.dart'), findsOneWidget);
    });

    testWidgets('clicking a suggestion inserts it and keeps the caret', (tester) async {
      await tester.pumpWidget(composer(canSend: true, canStop: false, mentionFiles: files));
      await tester.enterText(find.byType(TextField), '@main');
      await tester.pump();

      await tester.tap(find.text('main.dart'), kind: PointerDeviceKind.mouse);
      await tester.pump();

      expect(text.text, '@lib/main.dart ');
      expect(focus.hasFocus, isTrue);
    });

    testWidgets('an equal file list from a rebuild keeps the highlighted file', (tester) async {
      await tester.pumpWidget(composer(canSend: true, canStop: false, mentionFiles: files));
      await tester.enterText(find.byType(TextField), '@app');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      await tester.pumpWidget(
        composer(canSend: true, canStop: false, mentionFiles: <String>[...files]),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);

      expect(text.text, '@test/app_test.dart ');
    });

    testWidgets('an e-mail address is not a mention', (tester) async {
      await tester.pumpWidget(composer(canSend: true, canStop: false, mentionFiles: files));
      await tester.enterText(find.byType(TextField), 'mail me@app');
      await tester.pump();
      expect(find.text('app.dart'), findsNothing);
    });
  });

  group('@ from the run', () {
    const files = <String>['lib/main.dart', 'lib/src/error_view.dart'];
    const run = RunMentions(
      widget: RunMention(
        detail: 'BookingCard · booking_card.dart:42',
        text: '@widget BookingCard (lib/booking_card.dart:42)',
      ),
      error: RunMention(
        detail: 'Layout overflow',
        text: '@error Layout overflow (booking_card.dart:42:12)',
      ),
    );

    const withShot = RunMentions(
      widget: RunMention(
        detail: 'BookingCard · booking_card.dart:42',
        text: '@widget BookingCard (lib/booking_card.dart:42)',
      ),
      error: RunMention(
        detail: 'Layout overflow',
        text: '@error Layout overflow (booking_card.dart:42:12)',
      ),
      screenshot: RunMention(
        detail: '09:05:07',
        text: '@.dart_tool/flutter_code_agent/screenshots/screenshot-1.png',
      ),
    );

    Widget withRun({RunMentions? context = run}) =>
        composer(canSend: true, canStop: false, mentionFiles: files, runContext: context);

    testWidgets('the menu offers the picked widget, the last error and the screenshot', (
      tester,
    ) async {
      await tester.pumpWidget(withRun());
      await tester.enterText(find.byType(TextField), '@');
      await tester.pump();

      expect(find.text('From the run'), findsOneWidget);
      expect(find.text('Selected widget'), findsOneWidget);
      expect(find.text('BookingCard · booking_card.dart:42'), findsOneWidget);
      expect(find.text('Last error'), findsOneWidget);
      expect(find.text('Layout overflow'), findsOneWidget);
      expect(find.text('Screenshot'), findsOneWidget);
      // The run rows sit above the files.
      expect(
        tester.getTopLeft(find.text('Selected widget')).dy,
        lessThan(tester.getTopLeft(find.text('main.dart')).dy),
      );
    });

    testWidgets('Enter inserts the widget, a click inserts the error', (tester) async {
      await tester.pumpWidget(withRun());
      await tester.enterText(find.byType(TextField), '@');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(text.text, '@widget BookingCard (lib/booking_card.dart:42) ');

      text.clear();
      await tester.enterText(find.byType(TextField), '@');
      await tester.pump();
      await tester.tap(find.text('Last error'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(text.text, '@error Layout overflow (booking_card.dart:42:12) ');
    });

    testWidgets('without a shot the Screenshot row says how to take one and cannot be chosen', (
      tester,
    ) async {
      await tester.pumpWidget(withRun());
      await tester.enterText(find.byType(TextField), '@');
      await tester.pump();
      expect(find.text('Take one in the Run tab'), findsOneWidget);

      await tester.tap(find.text('Screenshot'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(text.text, '@');
      expect(find.text('Screenshot'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(text.text, '@lib/main.dart ');
    });

    testWidgets('with a shot the Screenshot row shows its time and inserts the path', (
      tester,
    ) async {
      await tester.pumpWidget(withRun(context: withShot));
      await tester.enterText(find.byType(TextField), '@');
      await tester.pump();

      expect(find.text('09:05:07'), findsOneWidget);
      expect(find.text('Take one in the Run tab'), findsNothing);

      await tester.tap(find.text('Screenshot'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(text.text, '@.dart_tool/flutter_code_agent/screenshots/screenshot-1.png ');
    });

    testWidgets('a shot alone is enough to open the run section', (tester) async {
      await tester.pumpWidget(
        withRun(
          context: const RunMentions(
            screenshot: RunMention(
              detail: '09:05:07',
              text: '@.dart_tool/flutter_code_agent/screenshots/screenshot-1.png',
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), '@shot');
      await tester.pump();

      expect(find.text('From the run'), findsOneWidget);
      expect(find.text('Screenshot'), findsOneWidget);
      expect(find.text('Selected widget'), findsNothing);
    });

    testWidgets('typing narrows the run rows like the files', (tester) async {
      await tester.pumpWidget(withRun());
      await tester.enterText(find.byType(TextField), '@err');
      await tester.pump();

      expect(find.text('Last error'), findsOneWidget);
      expect(find.text('Selected widget'), findsNothing);
      expect(find.text('Screenshot'), findsNothing);
    });

    testWidgets('a made-up offer is marked Preview in the section title', (tester) async {
      const preview = RunMentions(
        isPreview: true,
        widget: RunMention(
          detail: 'BookingCard · booking_card.dart:42',
          text: '@widget BookingCard',
        ),
      );
      await tester.pumpWidget(withRun(context: preview));
      await tester.enterText(find.byType(TextField), '@');
      await tester.pump();

      expect(find.text('From the run'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(MentionSuggestions), matching: find.byType(PreviewBadge)),
        findsOneWidget,
      );

      await tester.pumpWidget(withRun());
      await tester.pump();
      expect(find.text('From the run'), findsOneWidget);
      expect(find.byType(PreviewBadge), findsNothing, reason: 'a real offer has no badge');
    });

    testWidgets('without anything from the run there is no section', (tester) async {
      await tester.pumpWidget(withRun(context: const RunMentions()));
      await tester.enterText(find.byType(TextField), '@');
      await tester.pump();
      expect(find.text('From the run'), findsNothing);
      expect(find.text('main.dart'), findsOneWidget);

      await tester.pumpWidget(withRun(context: null));
      expect(find.text('From the run'), findsNothing);
    });
  });

  group('/ commands', () {
    const commands = <SlashCommand>[
      SlashCommand(name: 'compact', description: 'Compact the chat', source: SlashSource.agent),
      SlashCommand(name: 'init', description: 'Write AGENTS.md', source: SlashSource.agent),
      SlashCommand(name: 'review', source: SlashSource.agent),
    ];

    Widget withCommands({
      VoidCallback? onSend,
      RunMentions? runContext,
      ValueChanged<String>? onAppCommand,
    }) => composer(
      canSend: true,
      canStop: false,
      onSend: onSend,
      commands: commands,
      runContext: runContext,
      onAppCommand: onAppCommand,
    );

    testWidgets('typing / at the start suggests commands and Enter inserts one', (tester) async {
      var sent = 0;
      await tester.pumpWidget(withCommands(onSend: () => sent++));
      await tester.enterText(find.byType(TextField), '/comp');
      await tester.pump();

      expect(find.text('/compact'), findsOneWidget);
      expect(find.text('Compact the chat'), findsOneWidget);
      expect(find.text('/init'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(sent, 0);
      expect(text.text, '/compact ');
      expect(text.selection, const TextSelection.collapsed(offset: 9));
      expect(find.text('/compact'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(sent, 1);
    });

    testWidgets('the list has an App and an Agent section', (tester) async {
      await tester.pumpWidget(withCommands());
      await tester.enterText(find.byType(TextField), '/');
      await tester.pump();

      expect(find.text('App'), findsOneWidget);
      expect(find.text('Agent'), findsOneWidget);
      expect(find.text('/run'), findsOneWidget);
      expect(find.text('/compact'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('/run')).dy,
        lessThan(tester.getTopLeft(find.text('/compact')).dy),
      );
    });

    testWidgets('an empty section is hidden', (tester) async {
      await tester.pumpWidget(withCommands());
      await tester.enterText(find.byType(TextField), '/comp');
      await tester.pump();

      expect(find.text('App'), findsNothing);
      expect(find.text('Agent'), findsOneWidget);
    });

    testWidgets('arrows choose among the enabled commands, Tab inserts', (tester) async {
      await tester.pumpWidget(withCommands());
      await tester.enterText(find.byType(TextField), '/');
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      expect(text.text, '/init ');
    });

    testWidgets('a / in the middle of text is not a command', (tester) async {
      await tester.pumpWidget(withCommands());
      await tester.enterText(find.byType(TextField), 'try /comp');
      await tester.pump();
      expect(find.text('/compact'), findsNothing);

      await tester.enterText(find.byType(TextField), '/compact now');
      await tester.pump();
      expect(find.text('/compact'), findsNothing);
    });

    testWidgets('app commands that cannot run now are shown with why, and not inserted', (
      tester,
    ) async {
      var sent = 0;
      final called = <String>[];
      // The field itself also shows the typed `/run`.
      final row = find.descendant(of: find.byType(CommandSuggestions), matching: find.text('/run'));
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          onSend: () => sent++,
          commands: commands,
          onAppCommand: called.add,
        ),
      );
      await tester.enterText(find.byType(TextField), '/run');
      await tester.pump();

      expect(row, findsOneWidget);
      expect(find.text('Choose a device'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.tap(row, kind: PointerDeviceKind.mouse);
      await tester.pump();

      expect(text.text, '/run');
      expect(sent, 0);
      expect(called, isEmpty);
      expect(row, findsOneWidget);
    });

    testWidgets('without a running app reload, restart and screenshot say the app is not running', (
      tester,
    ) async {
      await tester.pumpWidget(withCommands(runContext: const RunMentions(canStart: true)));
      await tester.enterText(find.byType(TextField), '/re');
      await tester.pump();

      expect(find.text('App is not running'), findsNWidgets(3));
      expect(find.text('Choose a device'), findsNothing);
    });

    testWidgets('/run is enabled when the app can start; choosing it calls onAppCommand', (
      tester,
    ) async {
      final called = <String>[];
      await tester.pumpWidget(
        withCommands(runContext: const RunMentions(canStart: true), onAppCommand: called.add),
      );
      await tester.enterText(find.byType(TextField), '/run');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(called, <String>['run']);
      expect(text.text, isEmpty);
    });

    testWidgets('with a running app /reload calls onAppCommand and empties the field', (
      tester,
    ) async {
      final called = <String>[];
      await tester.pumpWidget(
        withCommands(
          runContext: const RunMentions(canReload: true, canScreenshot: true),
          onAppCommand: called.add,
        ),
      );
      await tester.enterText(find.byType(TextField), '/reload');
      await tester.pump();
      expect(find.text('App is not running'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(called, <String>['reload']);
      expect(text.text, isEmpty);
      expect(find.byType(CommandSuggestions), findsNothing);
    });

    testWidgets('clicking /screenshot calls onAppCommand', (tester) async {
      final called = <String>[];
      await tester.pumpWidget(
        withCommands(
          runContext: const RunMentions(canReload: true, canScreenshot: true),
          onAppCommand: called.add,
        ),
      );
      await tester.enterText(find.byType(TextField), '/screen');
      await tester.pump();
      await tester.tap(
        find.descendant(of: find.byType(CommandSuggestions), matching: find.text('/screenshot')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();

      expect(called, <String>['screenshot']);
      expect(text.text, isEmpty);
    });

    testWidgets('Escape closes the list for this /, a new one reopens it', (tester) async {
      var sent = 0;
      await tester.pumpWidget(withCommands(onSend: () => sent++));
      await tester.enterText(find.byType(TextField), '/co');
      await tester.pump();
      expect(find.text('/compact'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('/compact'), findsNothing);
      await tester.enterText(find.byType(TextField), '/com');
      await tester.pump();
      expect(find.text('/compact'), findsNothing);

      await tester.enterText(find.byType(TextField), '');
      await tester.enterText(find.byType(TextField), '/co');
      await tester.pump();
      expect(find.text('/compact'), findsOneWidget);
    });

    testWidgets('clicking a command inserts it and keeps the caret', (tester) async {
      await tester.pumpWidget(withCommands());
      await tester.enterText(find.byType(TextField), '/rev');
      await tester.pump();

      await tester.tap(find.text('/review'), kind: PointerDeviceKind.mouse);
      await tester.pump();

      expect(text.text, '/review ');
      expect(focus.hasFocus, isTrue);
    });

    testWidgets('without matches Enter sends the text', (tester) async {
      var sent = 0;
      await tester.pumpWidget(withCommands(onSend: () => sent++));
      await tester.enterText(find.byType(TextField), '/zzz');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(sent, 1);
    });

    testWidgets('new commands from the agent show up in an open list', (tester) async {
      await tester.pumpWidget(composer(canSend: true, canStop: false));
      await tester.enterText(find.byType(TextField), '/comp');
      await tester.pump();
      expect(find.text('/compact'), findsNothing);

      await tester.pumpWidget(withCommands());
      expect(find.text('/compact'), findsOneWidget);
    });

    testWidgets('an equal list from a rebuild keeps the highlighted command', (tester) async {
      await tester.pumpWidget(composer(canSend: true, canStop: false, commands: commands));
      await tester.enterText(find.byType(TextField), '/');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      await tester.pumpWidget(
        composer(canSend: true, canStop: false, commands: <SlashCommand>[...commands]),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);

      expect(text.text, '/init ');
    });

    testWidgets('new commands keep the highlight on the command that is still listed', (
      tester,
    ) async {
      await tester.pumpWidget(composer(canSend: true, canStop: false, commands: commands));
      await tester.enterText(find.byType(TextField), '/');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          commands: <SlashCommand>[
            const SlashCommand(name: 'aaa', source: SlashSource.agent),
            ...commands,
          ],
        ),
      );
      expect(find.text('/aaa'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);

      expect(text.text, '/init ');
    });

    testWidgets('@ mentions still work next to commands', (tester) async {
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          commands: commands,
          mentionFiles: const <String>['pubspec.yaml'],
        ),
      );
      await tester.enterText(find.byType(TextField), '/compact @pub');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(text.text, '/compact @pubspec.yaml ');
    });
  });

  group('the messages sent before', () {
    const history = <String>['first', 'second\nline', 'third'];

    Future<void> pump(
      WidgetTester tester, {
      List<SlashCommand> commands = const <SlashCommand>[],
      bool Function(KeyEvent event)? onPendingKey,
    }) async {
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          history: history,
          commands: commands,
          onPendingKey: onPendingKey,
        ),
      );
      focus.requestFocus();
      await tester.pump();
    }

    Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    testWidgets('come back with ↑ and go with ↓', (tester) async {
      await pump(tester);
      final seen = <String>[];
      for (final key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
      ]) {
        await press(tester, key);
        seen.add(text.text);
      }
      expect(seen, <String>[
        'third',
        'second\nline',
        'first',
        'first',
        'second\nline',
        'third',
        '',
        '',
      ]);
    });

    testWidgets('stay away from a text of the user', (tester) async {
      await pump(tester);
      await tester.enterText(find.byType(TextField), 'mine');
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(text.text, 'mine');

      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowUp);
      await tester.enterText(find.byType(TextField), 'third, edited');
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(text.text, 'third, edited');
    });

    testWidgets('leave the arrows to a waiting question', (tester) async {
      final keys = <LogicalKeyboardKey>[];
      await pump(
        tester,
        onPendingKey: (event) {
          keys.add(event.logicalKey);
          return true;
        },
      );
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(keys, <LogicalKeyboardKey>[LogicalKeyboardKey.arrowUp]);
      expect(text.text, isEmpty);
    });

    testWidgets('a command brought back opens no list', (tester) async {
      await tester.pumpWidget(
        composer(
          canSend: true,
          canStop: false,
          history: const <String>['before', '/compact'],
          commands: const <SlashCommand>[SlashCommand(name: 'compact', source: SlashSource.agent)],
        ),
      );
      focus.requestFocus();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(text.text, '/compact');
      expect(find.byType(CommandSuggestions), findsNothing);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(text.text, 'before');
    });
  });
}
