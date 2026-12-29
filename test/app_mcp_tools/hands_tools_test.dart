import 'package:flutter_code_agent/_core/app_mcp/app_mcp_server.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_tool.dart';
import 'package:flutter_code_agent/app_hands/data/app_hands_repository.dart';
import 'package:flutter_code_agent/app_hands/models/hands_failure.dart';
import 'package:flutter_code_agent/app_hands/models/ui_element.dart';
import 'package:flutter_code_agent/app_mcp_tools/data/hands_tools.dart';
import 'package:flutter_code_agent/app_run/models/log_entry.dart';
import 'package:flutter_code_agent/app_run/models/run_error.dart';
import 'package:flutter_code_agent/app_run/models/run_error_kind.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/scripted_app_hands_repository.dart';
import '../support/scripted_app_run_repository.dart';

const AppMcpCaller _chat1 = (sessionId: 10, projectId: 1);

String _text(AppMcpResult result) => switch (result) {
  AppMcpText(:final text) => text,
  AppMcpError(:final message) => 'ERROR: $message',
  AppMcpImage(:final caption) => 'IMAGE $caption',
};

void main() {
  late ScriptedAppRunRepository runs;
  late ScriptedAppHandsRepository hands;

  setUp(() {
    runs = ScriptedAppRunRepository(step: const Duration(milliseconds: 1));
    hands = ScriptedAppHandsRepository(
      elements: const <UiElement>[
        UiElement(id: 'e1', kind: 'FilledButton', text: 'Pay', visible: true),
        UiElement(id: 'e2', kind: 'TextField', text: 'Name', value: '', visible: true),
      ],
    );
  });
  tearDown(() => runs.dispose());

  List<AppMcpTool> tools() => handsTools(hands: hands, runs: runs, late: Duration.zero);

  Future<String> call(String name, [Map<String, Object?> arguments = const <String, Object?>{}]) =>
      tools().singleWhere((tool) => tool.name == name).call(_chat1, arguments).then(_text);

  test('the tools that act are those the user is asked about', () {
    expect(tools().map((tool) => tool.name).toSet(), <String>{'ui_elements', ...appMcpActingTools});
  });

  test('the tools take no arguments they do not know', () {
    // The card would show them to the user, and the tool ignore them.
    for (final tool in tools()) {
      expect(tool.inputSchema['additionalProperties'], isFalse, reason: tool.name);
    }
  });

  test('of two taps at once each has the errors of its own', () async {
    var taps = 0;
    hands.onAction = () => runs.addLog(1, LogLevel.error, 'boom ${++taps}');
    final tap = tools().singleWhere((tool) => tool.name == 'tap');

    final [first, second] = await Future.wait<String>(<Future<String>>[
      tap.call(_chat1, const <String, Object?>{'element': 'e1'}).then(_text),
      tap.call(_chat1, const <String, Object?>{'element': 'e1'}).then(_text),
    ]);

    expect(first, allOf(contains('boom 1'), isNot(contains('boom 2'))));
    expect(second, allOf(contains('boom 2'), isNot(contains('boom 1'))));
  });

  test('ui_elements lists the screen', () async {
    final text = await call('ui_elements');

    expect(text, startsWith('Screen 800x600'));
    expect(text, contains('e1 FilledButton "Pay"'));
  });

  test('tap taps an element and says what it was', () async {
    expect(await call('tap', <String, Object?>{'element': 'e1'}), contains('Tapped "Pay"'));
    expect(hands.calls, <String>['tap 1 e1']);
  });

  test('tap taps a point', () async {
    expect(await call('tap', <String, Object?>{'x': 10, 'y': 20.5}), contains('10,20.5'));
    expect(hands.calls, <String>['tapAt 1 10.0 20.5']);
  });

  for (final arguments in const <Map<String, Object?>>[
    <String, Object?>{},
    <String, Object?>{'x': 10},
    <String, Object?>{'element': 'e1', 'x': 10, 'y': 20},
    <String, Object?>{'element': 7},
  ]) {
    test('tap refuses $arguments', () async {
      expect(await call('tap', arguments), startsWith('ERROR: '));
      expect(hands.calls, isEmpty);
    });
  }

  test('enter_text says what the field has then', () async {
    hands.field = const UiElement(
      id: 'e2',
      kind: 'TextField',
      text: 'Name',
      value: 'Ann',
      visible: true,
    );

    final text = await call('enter_text', <String, Object?>{'element': 'e2', 'text': 'Ann B'});

    expect(hands.calls, <String>['enterText 1 e2 "Ann B" false']);
    expect(text, contains('value="Ann"'));
  });

  test('enter_text can clear a field and submit it', () async {
    final text = await call('enter_text', <String, Object?>{
      'element': 'e2',
      'text': '',
      'submit': true,
    });

    expect(hands.calls, <String>['enterText 1 e2 "" true']);
    expect(text, contains('no longer on the screen'));
  });

  test('enter_text needs an element and a text', () async {
    expect(await call('enter_text', <String, Object?>{'text': 'x'}), startsWith('ERROR: '));
    expect(await call('enter_text', <String, Object?>{'element': 'e2'}), startsWith('ERROR: '));
    expect(hands.calls, isEmpty);
  });

  test('scroll says how far it went', () async {
    final text = await call('scroll', <String, Object?>{'direction': 'down', 'distance': 300});

    expect(hands.calls, <String>['scroll 1 down 300.0 null null']);
    expect(text, contains('300'));
    expect(text, contains('500'));
  });

  test('scroll gives the element it looked for', () async {
    hands.scrolled = const ScrollResult(
      moved: 900,
      found: UiElement(id: 'e9', kind: 'ListTile', text: 'Item 9', visible: true),
    );

    final text = await call('scroll', <String, Object?>{'direction': 'down', 'until': 'Item 9'});

    expect(hands.calls, <String>['scroll 1 down null Item 9 null']);
    expect(text, contains('e9 ListTile "Item 9"'));
  });

  test('scroll says that the text is not there', () async {
    hands.scrolled = const ScrollResult(moved: 900, left: 0);
    expect(
      await call('scroll', <String, Object?>{'direction': 'down', 'until': 'Item 9'}),
      allOf(contains('not found'), contains('end')),
    );
    hands.scrolled = const ScrollResult(moved: 900, left: 4000);
    expect(
      await call('scroll', <String, Object?>{'direction': 'down', 'until': 'Item 9'}),
      allOf(contains('not found'), contains('4000')),
    );
  });

  for (final arguments in const <Map<String, Object?>>[
    <String, Object?>{},
    <String, Object?>{'direction': 'sideways'},
    <String, Object?>{'direction': 'down', 'distance': -5},
    <String, Object?>{'direction': 'down', 'until': '  '},
  ]) {
    test('scroll refuses $arguments', () async {
      expect(await call('scroll', arguments), startsWith('ERROR: '));
      expect(hands.calls, isEmpty);
    });
  }

  test('a failure is an error for the agent', () async {
    hands.failure = const HandsFailure('App is not running');

    for (final (name, arguments) in const <(String, Map<String, Object?>)>[
      ('ui_elements', <String, Object?>{}),
      ('tap', <String, Object?>{'element': 'e1'}),
      ('enter_text', <String, Object?>{'element': 'e2', 'text': 'x'}),
      ('scroll', <String, Object?>{'direction': 'up'}),
    ]) {
      expect(await call(name, arguments), 'ERROR: App is not running');
    }
  });

  group('the errors of the app', () {
    const overflow = RunError(
      kind: RunErrorKind.layoutOverflow,
      title: 'Layout overflow',
      message: 'A RenderFlex overflowed by 42 pixels',
    );

    test('that came with the action are in the answer, older ones are not', () async {
      runs.addLog(1, LogLevel.error, 'old trouble');
      hands.onAction = () => runs
        ..addLog(1, LogLevel.info, 'all fine')
        ..addLog(1, LogLevel.error, 'Unhandled Exception: boom');

      final text = await call('tap', <String, Object?>{'element': 'e1'});

      expect(text, contains('Tapped "Pay"'));
      expect(text, contains('Unhandled Exception: boom'));
      expect(text, isNot(contains('old trouble')));
      expect(text, isNot(contains('all fine')));
    });

    test('are given with their place when the app reported them as such', () async {
      hands.onAction = () => runs.addLog(1, LogLevel.error, 'overflow', error: overflow);

      expect(
        await call('tap', <String, Object?>{'element': 'e1'}),
        contains('A RenderFlex overflowed by 42 pixels'),
      );
    });

    test('are in the answer of an action that failed too', () async {
      hands
        ..failure = const HandsFailure('The app did not answer.')
        ..onAction = () => runs.addLog(1, LogLevel.error, 'boom');

      expect(
        await call('tap', <String, Object?>{'element': 'e1'}),
        allOf(startsWith('ERROR: The app did not answer.'), contains('boom')),
      );
    });

    test('are limited', () async {
      hands.onAction = () {
        for (var i = 0; i < 500; i++) {
          runs.addLog(1, LogLevel.error, 'line $i');
        }
      };

      final text = await call('tap', <String, Object?>{'element': 'e1'});

      expect(text, contains('line 0'));
      expect(text, isNot(contains('line 499')));
      expect(text, contains('app_logs'));
    });

    test('of another project are not', () async {
      hands.onAction = () => runs.addLog(2, LogLevel.error, 'boom');

      expect(await call('tap', <String, Object?>{'element': 'e1'}), isNot(contains('boom')));
    });
  });
}
