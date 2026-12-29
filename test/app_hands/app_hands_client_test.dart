import 'dart:async';

import 'package:flutter_code_agent/app_hands/data/app_hands_client.dart';
import 'package:flutter_code_agent/app_hands/models/hands_failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vm_service/vm_service.dart';

import '../support/scripted_vm_service.dart';

/// The token the app has to answer [expression] with.
String _token(String expression) =>
    RegExp("'request': '([^']+)'").firstMatch(expression)!.group(1)!;

Matcher _fails(String message) =>
    throwsA(isA<HandsFailure>().having((e) => e.message, 'message', contains(message)));

void main() {
  late ScriptedVmService vm;
  late AppHandsClient client;

  void start({Map<String, List<String>>? isolates}) {
    vm = ScriptedVmService(
      isolates: isolates ?? <String, List<String>>{'isolates/1': inspectorExtensions},
    )..libraries = const <String>[handsLibrary, inspectorLibrary];
    client = AppHandsClient.attach(
      vm.service,
      timeout: const Duration(milliseconds: 200),
      starting: const Duration(milliseconds: 100),
      stillness: const Duration(milliseconds: 100),
    );
  }

  setUp(start);
  tearDown(() => client.close());

  /// Makes the app answer every program with [data].
  void answers(Map<String, Object?> data) => vm.onEvaluate = (expression) {
    if (expression.contains('postEvent')) {
      final token = _token(expression);
      scheduleMicrotask(
        () => vm.emitExtension(handsEvent, <String, Object?>{'request': token, ...data}),
      );
    }
    return 'sent';
  };

  test('runs a program in the isolate that has the inspector and takes its answer', () async {
    start(
      isolates: <String, List<String>>{
        'isolates/1': <String>['ext.dart.io.getVersion'],
        'isolates/2': inspectorExtensions,
      },
    );
    answers(<String, Object?>{'ok': 3});

    final isolate = await client.isolate();
    final answer = await client.run(isolate, "answer({'ok': 1 + 2});");

    expect(isolate.id, 'isolates/2');
    expect(answer['ok'], 3);
    final program = vm.requestsTo('evaluate').last;
    expect(program['isolateId'], 'isolates/2');
    expect(program['targetId'], 'libraries/$handsLibrary');
    expect(program['scope'], <String, Object?>{'tools': 'objects/value'});
    expect(program['expression'], contains("answer({'ok': 1 + 2});"));
  });

  test('an answer to another program is not taken', () async {
    vm.onEvaluate = (expression) {
      if (expression.contains('postEvent')) {
        final token = _token(expression);
        scheduleMicrotask(
          () => vm
            ..emitExtension(handsEvent, const <String, Object?>{'request': 'old', 'ok': 1})
            ..emitExtension(handsEvent, <String, Object?>{'request': token, 'ok': 2}),
        );
      }
      return 'sent';
    };

    expect((await client.run(await client.isolate(), ''))['ok'], 2);
  });

  test('what the program threw is the failure', () async {
    answers(<String, Object?>{'error': 'Bad state: no'});

    await expectLater(client.run(await client.isolate(), ''), _fails('Bad state: no'));
  });

  test('a program that does not compile is a failure', () async {
    vm.onEvaluate = (expression) =>
        expression.contains('postEvent') ? Exception('no such method') : 'x';

    await expectLater(client.run(await client.isolate(), ''), _fails('no such method'));
  });

  test('an app that does not answer is a failure', () async {
    vm.onEvaluate = (_) => 'sent';

    await expectLater(client.run(await client.isolate(), ''), _fails('did not answer'));
  });

  test('an app that hangs is a failure', () async {
    final isolate = await client.isolate();
    vm.unanswered.add('evaluate');

    await expectLater(client.run(isolate, ''), _fails('did not answer'));
  });

  test('waits for an app that is starting again', () async {
    start(isolates: <String, List<String>>{'isolates/2': <String>[]});
    final isolate = client.isolate();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    vm.isolates['isolates/2'] = inspectorExtensions;

    expect((await isolate).id, 'isolates/2');
  });

  test('an app may take longer to start than to answer', () async {
    start(isolates: <String, List<String>>{'isolates/2': <String>[]});
    final slow = AppHandsClient.attach(
      vm.service,
      timeout: const Duration(milliseconds: 50),
      starting: const Duration(milliseconds: 400),
    );
    addTearDown(slow.close);
    final isolate = slow.isolate();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    vm.isolates['isolates/2'] = inspectorExtensions;

    expect((await isolate).id, 'isolates/2');
  });

  test('a program is not sent once the call has failed', () async {
    final isolate = await client.isolate();
    final expressions = <String>[];
    vm.onEvaluate = (expression) {
      expressions.add(expression);
      return 'sent';
    };
    final awake = Completer<void>();
    vm.busy = awake.future;
    // The limit of a call that settles is longer than the time a program has to begin.
    await expectLater(client.run(isolate, '', settle: true), _fails('did not answer'));
    awake.complete();
    await pumpEventQueue();

    expect(expressions.where((expression) => expression.contains('postEvent')), isEmpty);
  });

  test('a program knows since when its call waits', () async {
    answers(<String, Object?>{'ok': true});
    await client.run(await client.isolate(), '');

    final [tools, program] = vm.requestsTo('evaluate');
    expect(tools['expression'], contains('Stopwatch()..start()'));
    expect(program['expression'], contains('tools[2].elapsedMilliseconds >'));
  });

  test('an app without the inspector is a failure', () async {
    start(
      isolates: <String, List<String>>{
        'isolates/1': <String>['ext.dart.io.getVersion'],
      },
    );

    await expectLater(client.isolate(), _fails('debug'));
  });

  test('a paused app is a failure', () async {
    vm.pausedAt = EventKind.kPauseBreakpoint;

    await expectLater(client.isolate(), _fails('paused'));
  });

  test('waits until the app is still after an action', () async {
    late String token;
    vm.onEvaluate = (expression) {
      if (expression.contains('postEvent')) {
        token = _token(expression);
        scheduleMicrotask(
          () => vm.emitExtension(handsEvent, <String, Object?>{'request': token, 'ok': true}),
        );
      }
      return 'sent';
    };
    final isolate = await client.isolate();
    var done = false;
    final result = client.run(isolate, '', settle: true).then((answer) {
      done = true;
      return answer;
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(done, isFalse);
    vm.emitExtension(handsEvent, <String, Object?>{'request': token, 'still': true});

    expect((await result)['ok'], isTrue);
  });

  test('an app that went away after the action is no failure', () async {
    answers(<String, Object?>{'ok': true});
    final isolate = await client.isolate();
    final silent = client.run(isolate, '', settle: true);
    expect((await silent)['ok'], isTrue);

    final closed = client.run(isolate, '', settle: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await client.close();
    expect((await closed)['ok'], isTrue);
  });

  test('a program may be given more time', () async {
    vm.onEvaluate = (expression) {
      if (expression.contains('postEvent')) {
        final token = _token(expression);
        Timer(
          const Duration(milliseconds: 900),
          () => vm.emitExtension(handsEvent, <String, Object?>{'request': token, 'ok': true}),
        );
      }
      return 'sent';
    };
    final isolate = await client.isolate();

    final answer = await client.run(isolate, '', work: const Duration(milliseconds: 500));
    expect(answer['ok'], isTrue);
    await expectLater(client.run(isolate, ''), _fails('did not answer'));
  });

  test('a lost connection ends a program that waits', () async {
    vm.onEvaluate = (_) => 'sent';
    final isolate = await client.isolate();
    final result = expectLater(client.run(isolate, ''), throwsA(isA<HandsFailure>()));
    await client.close();

    await result;
    expect(vm.disposed, isTrue);
  });
}
