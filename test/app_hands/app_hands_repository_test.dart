import 'dart:async';

import 'package:flutter_code_agent/app_hands/data/app_hands_client.dart';
import 'package:flutter_code_agent/app_hands/data/app_hands_repository.dart';
import 'package:flutter_code_agent/app_hands/models/hands_failure.dart';
import 'package:flutter_code_agent/app_run/models/build_mode.dart';
import 'package:flutter_code_agent/app_run/models/device.dart';
import 'package:flutter_code_agent/app_run/models/run_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/scripted_vm_service.dart';

final Uri _uri = Uri.parse('ws://127.0.0.1:1234/abc=/ws');

RunRunning _running({BuildMode mode = BuildMode.debug, Uri? uri, bool connected = true}) =>
    RunRunning(
      device: const Device(
        id: 'macos',
        name: 'macOS',
        platform: DevicePlatform.macos,
        kind: DeviceKind.running,
      ),
      startedAt: DateTime.utc(2026, 12, 29),
      mode: mode,
      vmServiceUri: connected ? uri ?? _uri : null,
    );

Map<String, Object?> _button(String text, {String? id}) => <String, Object?>{
  'id': ?id,
  'kind': 'FilledButton',
  'text': text,
  'x': 1,
  'y': 2,
  'width': 3,
  'height': 4,
  'visible': true,
};

Matcher _fails(String message) =>
    throwsA(isA<HandsFailure>().having((e) => e.message, 'message', contains(message)));

void main() {
  late ScriptedVmService vm;
  late StreamController<RunState> states;
  late RunState run;
  late AppHandsRepositoryImpl hands;
  late int connections;

  /// The programs the app ran, in order.
  late List<String> programs;

  /// What the app answers, one after the other; the last one stays.
  late List<Map<String, Object?>> answers;

  /// What the app says when it is asked whether it moves; quiet when empty.
  late List<bool> moving;

  ScriptedVmService newVm() {
    final service = ScriptedVmService(
      isolates: <String, List<String>>{'isolates/1': inspectorExtensions},
    )..libraries = const <String>[handsLibrary, inspectorLibrary];
    return service
      ..onEvaluate = (expression) {
        if (expression.contains('hasScheduledFrame')) {
          return '${moving.isNotEmpty && moving.removeAt(0)}';
        }
        if (!expression.contains('postEvent')) return 'tools';
        programs.add(expression);
        final request = RegExp("'request': '([^']+)'").firstMatch(expression)!.group(1);
        final answer = answers.length > 1 ? answers.removeAt(0) : answers.single;
        scheduleMicrotask(
          () => service.emitExtension(handsEvent, <String, Object?>{'request': request, ...answer}),
        );
        return 'sent';
      };
  }

  setUp(() {
    states = StreamController<RunState>.broadcast();
    run = _running();
    programs = <String>[];
    moving = <bool>[];
    connections = 0;
    answers = <Map<String, Object?>>[
      <String, Object?>{
        'width': 800,
        'height': 600,
        'items': <Object?>[_button('Add', id: 'inspector-7'), _button('Pay', id: 'inspector-8')],
      },
    ];
    hands = AppHandsRepositoryImpl(
      currentRun: (_) => run,
      watchRun: (_) => states.stream,
      connect: (uri) async {
        connections++;
        vm = newVm();
        return AppHandsClient.attach(vm.service, timeout: const Duration(milliseconds: 300));
      },
      poll: const Duration(milliseconds: 1),
      stillness: const Duration(milliseconds: 60),
      loading: const Duration(milliseconds: 1),
      starting: const Duration(milliseconds: 100),
    );
  });

  tearDown(() async {
    await hands.dispose();
    await states.close();
  });

  test('waits for the address of the app, which a web app reports after its start', () async {
    run = _running(connected: false);
    final screen = hands.screen(1);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    run = _running();

    expect((await screen).elements, hasLength(2));
  });

  test('says when the app has no debug connection', () async {
    run = _running(connected: false);

    await expectLater(hands.screen(1), _fails('no debug connection'));
  });

  test('stops waiting for an app that ended', () async {
    run = _running(connected: false);
    final screen = expectLater(hands.screen(1), _fails('not running'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    run = const RunIdle();

    await screen;
  });

  test('gives the elements names of its own and never the same one twice', () async {
    final first = await hands.screen(1);
    final second = await hands.screen(1);

    expect(first.width, 800);
    expect(first.elements.map((e) => e.id), <String>['e1', 'e2']);
    expect(second.elements.map((e) => e.id), <String>['e3', 'e4']);
    expect(connections, 1);
  });

  test('taps an element of the last list', () async {
    await hands.screen(1);
    answers = <Map<String, Object?>>[
      <String, Object?>{'item': _button('Pay')},
    ];

    final tapped = await hands.tap(1, 'e2');

    expect(tapped.text, 'Pay');
    expect(programs.last, contains('inspector-8'.codeUnits.join(',')));
    expect(hands.known(1, 'e2')?.text, 'Pay');
  });

  test('an element of an earlier list is refused without asking the app', () async {
    await hands.screen(1);
    await hands.screen(1);
    programs.clear();

    await expectLater(hands.tap(1, 'e1'), _fails('ui_elements'));
    expect(programs, isEmpty);
    expect(hands.known(1, 'e1'), isNull);
  });

  test('the elements of the app before a hot restart are refused', () async {
    await hands.screen(1);
    vm.isolates
      ..remove('isolates/1')
      ..['isolates/2'] = inspectorExtensions;
    programs.clear();

    await expectLater(hands.tap(1, 'e1'), _fails('ui_elements'));
    expect(programs, isEmpty);
  });

  test('an element that is gone, covered or outside', () async {
    await hands.screen(1);
    answers = <Map<String, Object?>>[
      <String, Object?>{'gone': true},
    ];
    await expectLater(hands.tap(1, 'e1'), _fails('no longer there'));
    answers = <Map<String, Object?>>[
      <String, Object?>{'hidden': true},
    ];
    await expectLater(hands.tap(1, 'e1'), _fails('scroll'));
    answers = <Map<String, Object?>>[
      <String, Object?>{'outside': true},
    ];
    await expectLater(hands.tapAt(1, 5000, 5), _fails('outside'));
  });

  test('waits until the app is still, but not for an animation without an end', () async {
    answers = <Map<String, Object?>>[
      <String, Object?>{'ok': true},
    ];
    moving = <bool>[true, true, false, false, true];
    await hands.tapAt(1, 5, 5);
    expect(moving, <bool>[true]);

    moving = List<bool>.filled(100000, true, growable: true);
    await hands.tapAt(1, 5, 5).timeout(const Duration(seconds: 2));
  });

  test('an app that went away after the tap is no failure', () async {
    await hands.screen(1);
    answers = <Map<String, Object?>>[
      <String, Object?>{'item': _button('Quit')},
    ];
    final evaluate = vm.onEvaluate!;
    vm.onEvaluate = (expression) => expression.contains('hasScheduledFrame')
        ? Exception('the app is gone')
        : evaluate(expression);

    expect((await hands.tap(1, 'e1')).text, 'Quit');
  });

  test('types a text without putting it into the source', () async {
    await hands.screen(1);
    answers = <Map<String, Object?>>[
      <String, Object?>{'ok': true},
      <String, Object?>{
        'item': <String, Object?>{..._button('Name'), 'value': r'a$b'},
      },
    ];

    final field = await hands.enterText(1, 'e1', r"a${exit(1)}'b");

    expect(field?.value, r'a$b');
    expect(programs.where((program) => program.contains('exit(1)')), isEmpty);
  });

  test('refuses to type into what takes no text', () async {
    await hands.screen(1);
    answers = <Map<String, Object?>>[
      <String, Object?>{'notField': true},
    ];
    await expectLater(hands.enterText(1, 'e1', 'x'), _fails('not a text field'));
    answers = <Map<String, Object?>>[
      <String, Object?>{'readOnly': true},
    ];
    await expectLater(hands.enterText(1, 'e1', 'x'), _fails('read-only'));
  });

  test('a field that is gone after the text was sent is no failure', () async {
    await hands.screen(1);
    answers = <Map<String, Object?>>[
      <String, Object?>{'ok': true},
      <String, Object?>{'gone': true},
    ];

    expect(await hands.enterText(1, 'e1', 'x', submit: true), isNull);
  });

  test('scrolls once by a distance', () async {
    answers = <Map<String, Object?>>[
      <String, Object?>{'moved': 300, 'left': 20.5},
    ];

    final result = await hands.scroll(1, ScrollTowards.down, distance: 300);

    expect(result.moved, 300);
    expect(result.left, 20.5);
    expect(programs, hasLength(1));
  });

  test('scrolls until a text is seen and names the element', () async {
    answers = <Map<String, Object?>>[
      <String, Object?>{'moved': 300, 'left': 700},
      <String, Object?>{'moved': 300, 'left': 400},
      <String, Object?>{'item': _button('Item 9', id: 'inspector-9')},
    ];

    final result = await hands.scroll(1, ScrollTowards.down, until: 'item 9');

    expect(result.moved, 600);
    expect(result.found?.id, 'e1');
    expect(hands.known(1, 'e1')?.text, 'Item 9');
  });

  test('a list that loads more at its end is scrolled on', () async {
    answers = <Map<String, Object?>>[
      <String, Object?>{'end': true},
      <String, Object?>{'moved': 300, 'left': 0},
      <String, Object?>{'end': true},
      <String, Object?>{'end': true},
    ];

    final result = await hands.scroll(1, ScrollTowards.down, until: 'nowhere');

    expect(result.found, isNull);
    expect(result.moved, 300);
    expect(result.left, 0);
  });

  test('a screen that does not scroll', () async {
    answers = <Map<String, Object?>>[
      <String, Object?>{'none': true},
    ];

    await expectLater(hands.scroll(1, ScrollTowards.left), _fails('left'));
  });

  test('two calls go one after the other', () async {
    await hands.screen(1);
    answers = <Map<String, Object?>>[
      <String, Object?>{'item': _button('Add')},
      <String, Object?>{'gone': true},
      <String, Object?>{'item': _button('Pay')},
    ];

    final results = await Future.wait<String>(<Future<String>>[
      hands.tap(1, 'e1').then((e) => e.text),
      hands.tap(1, 'e1').then((e) => e.text, onError: (Object _) => 'gone'),
      hands.tap(1, 'e2').then((e) => e.text),
    ]);

    expect(results, <String>['Add', 'gone', 'Pay']);
  });

  test('needs a debug run', () async {
    run = const RunIdle();
    await expectLater(hands.screen(1), _fails('not running'));
    run = _running(mode: BuildMode.profile);
    await expectLater(hands.screen(1), _fails('debug'));
    expect(connections, 0);
  });

  test('another run gets a new connection, and its elements are not those of the first', () async {
    await hands.screen(1);
    final first = vm;
    run = _running(uri: Uri.parse('ws://127.0.0.1:9/x=/ws'));
    states.add(run);
    await pumpEventQueue();

    expect(first.disposed, isTrue);
    await expectLater(hands.tap(1, 'e1'), _fails('ui_elements'));
    expect((await hands.screen(1)).elements.first.id, 'e3');
    expect(connections, 2);
  });

  test('connects again after the connection was lost', () async {
    await hands.screen(1);
    await vm.service.dispose();
    await pumpEventQueue();

    await hands.screen(1);

    expect(connections, 2);
  });

  test('dispose closes the connection', () async {
    await hands.screen(1);
    await hands.dispose();

    expect(vm.disposed, isTrue);
    await expectLater(hands.screen(1), throwsA(isA<HandsFailure>()));
  });
}
