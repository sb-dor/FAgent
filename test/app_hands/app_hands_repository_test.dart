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

  ScriptedVmService newVm() {
    final service = ScriptedVmService(
      isolates: <String, List<String>>{'isolates/1': inspectorExtensions},
    )..libraries = const <String>[handsLibrary, inspectorLibrary];
    return service
      ..onEvaluate = (expression) {
        if (!expression.contains('postEvent')) return 'tools';
        programs.add(expression);
        final request = RegExp("'request': '([^']+)'").firstMatch(expression)!.group(1);
        final answer = answers.length > 1 ? answers.removeAt(0) : answers.single;
        scheduleMicrotask(
          () => service
            ..emitExtension(handsEvent, <String, Object?>{'request': request, ...answer})
            ..emitExtension(handsEvent, <String, Object?>{'request': request, 'still': true}),
        );
        return 'sent';
      };
  }

  setUp(() {
    states = StreamController<RunState>.broadcast();
    run = _running();
    programs = <String>[];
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

  test('knows the smallest element at a point', () async {
    Map<String, Object?> at(String text, String id, num size) => <String, Object?>{
      ..._button(text, id: id),
      'width': size,
      'height': size,
    };
    answers = <Map<String, Object?>>[
      <String, Object?>{
        'width': 800,
        'height': 600,
        'items': <Object?>[
          at('Card', 'inspector-1', 200),
          at('Pay', 'inspector-2', 20),
          <String, Object?>{...at('Hidden', 'inspector-3', 10), 'visible': false},
        ],
      },
    ];
    expect(hands.knownAt(1, 5, 5), isNull);
    await hands.screen(1);

    expect(hands.knownAt(1, 5, 5)?.text, 'Pay');
    expect(hands.knownAt(1, 100, 100)?.text, 'Card');
    expect(hands.knownAt(1, 500, 500), isNull);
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

  test('an element that is something else by now is left alone', () async {
    await hands.screen(1);
    answers = <Map<String, Object?>>[
      <String, Object?>{'changed': _button('Buy all')},
    ];

    await expectLater(hands.tap(1, 'e2'), _fails('"Buy all"'));
    // The app compares with what the list said, which is what the user was asked about.
    expect(programs.last, contains('Pay'.codeUnits.join(',')));
    await expectLater(hands.enterText(1, 'e2', 'x'), _fails('"Buy all"'));
    expect(programs.last, contains('Pay'.codeUnits.join(',')));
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
      <String, Object?>{'item': _button('Item 9', id: 'inspector-9'), 'moved': 600, 'left': 400},
    ];

    final result = await hands.scroll(1, ScrollTowards.down, until: 'item 9');

    expect(result.moved, 600);
    expect(result.left, 400);
    expect(result.found?.id, 'e1');
    expect(hands.known(1, 'e1')?.text, 'Item 9');
    expect(programs, hasLength(1));
  });

  test('a screen that does not scroll', () async {
    answers = <Map<String, Object?>>[
      <String, Object?>{'none': true},
    ];

    await expectLater(hands.scroll(1, ScrollTowards.left), _fails('left'));
  });

  test('a call waits for the answer to the one before', () async {
    await hands.screen(1);
    final before = programs.length;
    final awake = Completer<void>();
    vm.busy = awake.future;
    answers = <Map<String, Object?>>[
      <String, Object?>{'item': _button('Add')},
    ];
    final first = hands.tap(1, 'e1');
    final second = hands.tap(1, 'e2');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // Only the first call asked the app for its tools.
    expect(vm.requestsTo('evaluate').length - before * 2, 1);
    vm.busy = null;
    awake.complete();

    await Future.wait<Object?>(<Future<Object?>>[first, second]);
    expect(programs.length - before, 2);
  });

  test('a call that fails does not hold up the next', () async {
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
