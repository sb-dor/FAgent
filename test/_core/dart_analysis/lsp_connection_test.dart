import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_code_agent/_core/dart_analysis/lsp_connection.dart';
import 'package:flutter_code_agent/_core/dart_analysis/lsp_process.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/scripted_lsp_process.dart';

void main() {
  late ScriptedLspProcess process;
  late LspConnection connection;

  setUp(() {
    process = ScriptedLspProcess();
    connection = LspConnection(process);
  });

  tearDown(() => connection.close());

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('a request gets its result by id', () async {
    process.onMessage = (process, message) => process.reply(message, <String, Object?>{'ok': 1});

    final result = await connection.request('initialize', <String, Object?>{'a': 1});

    expect(result, <String, Object?>{'ok': 1});
    expect(process.received.single['method'], 'initialize');
    expect(process.received.single['params'], <String, Object?>{'a': 1});
    expect(process.received.single['jsonrpc'], '2.0');
  });

  test('an error response throws LspRequestException with code and message', () async {
    process.onMessage = (process, message) => process.send(<String, Object?>{
      'jsonrpc': '2.0',
      'id': message['id'],
      'error': <String, Object?>{'code': -32601, 'message': 'no such method'},
    });

    await expectLater(
      connection.request('nope', null),
      throwsA(
        isA<LspRequestException>()
            .having((e) => e.code, 'code', -32601)
            .having((e) => e.message, 'message', 'no such method'),
      ),
    );
  });

  test('an error whose message and code are not text and int still gives an exception', () async {
    process.onMessage = (process, message) => process.send(<String, Object?>{
      'jsonrpc': '2.0',
      'id': message['id'],
      'error': <String, Object?>{'code': 'bad', 'message': 42},
    });

    await expectLater(
      connection.request('nope', null),
      throwsA(
        isA<LspRequestException>()
            .having((e) => e.code, 'code', 0)
            .having((e) => e.message, 'message', '42'),
      ),
    );
  });

  test('a request without an answer times out', () async {
    await expectLater(
      connection.request('slow', null, timeout: const Duration(milliseconds: 20)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('a request without a timeout waits for the answer or the end of the connection', () {
    fakeAsync((async) {
      final connection = LspConnection(process = ScriptedLspProcess());
      final outcomes = <Object?>[];
      for (final method in <String>['answered', 'never']) {
        connection
            .request(method, null, timeout: null)
            .then(outcomes.add, onError: outcomes.add)
            .ignore();
      }
      async.elapse(const Duration(hours: 1));
      expect(outcomes, isEmpty);

      process.reply(process.received.first, 'late');
      async.flushMicrotasks();
      expect(outcomes, <Object?>['late']);

      process.exit().ignore();
      async.flushMicrotasks();
      expect(outcomes.last, isA<LspClosedException>());
    });
  });

  test('notifications arrive on the stream', () async {
    final received = <LspNotification>[];
    connection.notifications.listen(received.add);

    process.send(<String, Object?>{
      'jsonrpc': '2.0',
      'method': r'$/analyzerStatus',
      'params': <String, Object?>{'isAnalyzing': true},
    });
    await settle();

    expect(received.single.method, r'$/analyzerStatus');
    expect(received.single.params, <String, Object?>{'isAnalyzing': true});
  });

  test('onNotification gets a notification as it is read, and may throw', () async {
    final read = <String>[];
    connection.onNotification = (notification) {
      read.add(notification.method);
      throw StateError('hook');
    };
    final streamed = <String>[];
    connection.notifications.listen((notification) => streamed.add(notification.method));
    final answer = connection.request('ask', null);

    process.sendRaw(<int>[
      ...ScriptedLspProcess.frame(<String, Object?>{'jsonrpc': '2.0', 'method': 'first'}),
      ...ScriptedLspProcess.frame(<String, Object?>{'jsonrpc': '2.0', 'method': 'second'}),
      ...ScriptedLspProcess.frame(<String, Object?>{'jsonrpc': '2.0', 'id': 1, 'result': 'ok'}),
    ]);

    // Both were seen by the time the answer that follows them arrives.
    expect(await answer.then((result) => '$result after $read'), 'ok after [first, second]');
    await settle();
    expect(streamed, <String>['first', 'second']);
  });

  test('a server request is answered through onServerRequest', () async {
    connection.onServerRequest = (method, params) =>
        method == 'workspace/configuration' ? <Object?>[<String, Object?>{}] : null;

    process.send(<String, Object?>{
      'jsonrpc': '2.0',
      'id': 7,
      'method': 'workspace/configuration',
      'params': <String, Object?>{},
    });
    await settle();
    await settle();

    expect(process.received.single, <String, Object?>{
      'jsonrpc': '2.0',
      'id': 7,
      'result': <Object?>[<String, Object?>{}],
    });
  });

  test('two messages in one chunk and one message split in three chunks both parse', () async {
    final received = <String>[];
    connection.notifications.listen((n) => received.add(n.method));
    List<int> note(String method) =>
        ScriptedLspProcess.frame(<String, Object?>{'jsonrpc': '2.0', 'method': method});

    process.sendRaw(<int>[...note('a'), ...note('b')]);
    final split = note('c');
    process
      ..sendRaw(split.sublist(0, 5))
      ..sendRaw(split.sublist(5, 30))
      ..sendRaw(split.sublist(30));
    await settle();

    expect(received, <String>['a', 'b', 'c']);
  });

  group('however the bytes are split', () {
    List<int> note(String method, [Object? params]) => ScriptedLspProcess.frame(<String, Object?>{
      'jsonrpc': '2.0',
      'method': method,
      'params': ?params,
    });
    late List<LspNotification> received;

    setUp(() {
      received = <LspNotification>[];
      connection.notifications.listen(received.add);
    });

    List<String> methods() => <String>[for (final note in received) note.method];

    test('one byte at a time', () async {
      for (final byte in <int>[...note('a', 'Привет 👋'), ...note('b')]) {
        process.sendRaw(<int>[byte]);
      }
      await settle();

      expect(methods(), <String>['a', 'b']);
      expect(received.first.params, 'Привет 👋');
    });

    test('at every place of two messages', () async {
      final bytes = <int>[...note('a'), ...note('b')];
      for (var at = 0; at <= bytes.length; at++) {
        process
          ..sendRaw(bytes.sublist(0, at))
          ..sendRaw(bytes.sublist(at));
      }
      await settle();

      expect(methods(), <String>[
        for (var at = 0; at <= bytes.length; at++) ...<String>['a', 'b'],
      ]);
    });

    test('a chunk with the end of one, a whole one and the start of the next', () async {
      final first = note('a', 'x' * 5000);
      final last = note('c');
      process
        ..sendRaw(first.sublist(0, 3000))
        ..sendRaw(<int>[...first.sublist(3000), ...note('b'), ...last.sublist(0, 12)])
        ..sendRaw(last.sublist(12));
      await settle();

      expect(methods(), <String>['a', 'b', 'c']);
    });

    test('text before a header is skipped, also when it comes in pieces', () async {
      process
        ..sendRaw(ascii.encode('Warning: some'))
        ..sendRaw(ascii.encode('thing\r\n\r'))
        ..sendRaw(<int>[...ascii.encode('\n'), ...note('a')])
        ..sendRaw(<int>[...ascii.encode('More\r\n\r\n'), ...note('b')]);
      await settle();

      expect(methods(), <String>['a', 'b']);
    });

    test('an empty body is skipped and the next message arrives', () async {
      process
        ..sendRaw(ascii.encode('Content-Length: 0\r\n\r\n'))
        ..sendRaw(note('a'));
      await settle();

      expect(methods(), <String>['a']);
    });

    test('a chunk the process uses again afterwards does not change a message', () async {
      final bytes = Uint8List.fromList(note('a', 'x' * 100));
      final reused = Uint8List(bytes.length ~/ 2 + 1);
      final process = _SyncProcess();
      final connection = LspConnection(process);
      final first = connection.notifications.first;

      for (var at = 0; at < bytes.length; at += reused.length) {
        final end = at + reused.length < bytes.length ? at + reused.length : bytes.length;
        reused.setRange(0, end - at, bytes, at);
        process.out.add(Uint8List.sublistView(reused, 0, end - at));
      }

      expect((await first).params, 'x' * 100);
      await connection.close();
      await process.stop();
    });

    test('half a message at the end of stdout is dropped', () async {
      final bytes = note('b');
      process
        ..sendRaw(note('a'))
        ..sendRaw(bytes.sublist(0, bytes.length - 3));

      await process.exit();
      await connection.done;

      expect(methods(), <String>['a']);
    });

    test('a large message in many small pieces costs a pass over it, not one per piece', () async {
      final text = 'x' * (6 * 1024 * 1024);
      final bytes = Uint8List.fromList(note('large', text));
      final clock = Stopwatch()..start();
      const piece = 1024;
      for (var at = 0; at < bytes.length; at += piece) {
        final end = at + piece < bytes.length ? at + piece : bytes.length;
        process.sendRaw(Uint8List.sublistView(bytes, at, end));
      }
      while (received.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }

      expect((received.single.params! as String).length, text.length);
      // Well under 100 ms; copying what has arrived at every piece moves 36 GB.
      expect(clock.elapsed, lessThan(const Duration(seconds: 1)));
    });
  });

  test('what is written is one list of bytes, not of integers', () {
    connection.notify('initialized', <String, Object?>{'text': 'Привет'});

    expect(process.writes.single, isA<Uint8List>());
  });

  test('Content-Length counts UTF-8 bytes: a Cyrillic and emoji message round-trips', () async {
    const text = 'Привет 👋 мир';
    process.onMessage = (process, message) =>
        process.reply(message, (message['params']! as Map<String, Object?>)['text']);

    final result = await connection.request('echo', <String, Object?>{'text': text});

    expect(result, text);
    final written = process.writes.single;
    final header = ascii.decode(written.sublist(0, written.indexOf(13)));
    final body = utf8.encode(jsonEncode(process.received.single));
    expect(header, 'Content-Length: ${body.length}');
  });

  test('written messages carry a correct Content-Length', () {
    connection.notify('initialized', <String, Object?>{});

    final written = process.writes.single;
    final text = utf8.decode(written);
    final length = int.parse(RegExp(r'Content-Length: (\d+)').firstMatch(text)!.group(1)!);
    expect(written.length - (text.indexOf('\r\n\r\n') + 4), length);
  });

  test('after the process exits, pending and new requests fail with LspClosedException', () async {
    final pending = connection.request('waits', null);

    await process.exit();

    await expectLater(pending, throwsA(isA<LspClosedException>()));
    await expectLater(connection.request('late', null), throwsA(isA<LspClosedException>()));
    await connection.done;
  });

  group('a message over 256 KB', () {
    final large = 'x' * (300 * 1024);

    List<int> note(String method) =>
        ScriptedLspProcess.frame(<String, Object?>{'jsonrpc': '2.0', 'method': method});

    List<int> answer(int id, Object? result) =>
        ScriptedLspProcess.frame(<String, Object?>{'jsonrpc': '2.0', 'id': id, 'result': result});

    test('between two small ones arrives whole and in order', () async {
      final events = <Object?>[];
      final last = Completer<void>();
      connection.notifications.listen((n) {
        events.add(n.method);
        if (n.method == 'after') last.complete();
      });
      final response = connection.request('big', null).then(events.add);

      process.sendRaw(<int>[...note('before'), ...answer(1, large), ...note('after')]);
      await (response, last.future).wait;

      expect(events, <Object?>['before', large, 'after']);
    });

    test(
      'small messages are still handled in the same turn when nothing large is waiting',
      () async {
        final handled = <String>[];
        connection.onServerRequest = (method, params) {
          handled.add(method);
          return null;
        };
        List<int> ask(int id, String method) => ScriptedLspProcess.frame(<String, Object?>{
          'jsonrpc': '2.0',
          'id': id,
          'method': method,
        });

        process.sendRaw(ask(1, 'first'));
        await Future<void>.microtask(() {});
        expect(handled, <String>['first']);

        final response = connection.request('big', null);
        process.sendRaw(answer(1, large));
        await response;
        process.sendRaw(ask(2, 'second'));
        await Future<void>.microtask(() {});
        expect(handled, <String>['first', 'second']);
      },
    );

    test('closing while it is decoded fails its request and nothing is thrown later', () async {
      final handled = <String>[];
      connection.onServerRequest = (method, params) {
        handled.add(method);
        return null;
      };
      final response = expectLater(
        connection.request('big', null),
        throwsA(isA<LspClosedException>()),
      );
      process
        ..send(<String, Object?>{'jsonrpc': '2.0', 'id': 9, 'method': 'big', 'params': large})
        ..sendRaw(answer(1, large));
      await settle();

      await connection.close();
      await response;
      // Long enough for the decoding to finish.
      await Future<void>.delayed(const Duration(milliseconds: 500));

      expect(handled, isEmpty);
    });

    test('that arrived before the process exited is still delivered', () async {
      final waits = expectLater(
        connection.request('waits', null),
        throwsA(isA<LspClosedException>()),
      );
      final response = connection.request('big', null);
      process.sendRaw(answer(2, large));

      await process.exit();

      expect(await response, large);
      await waits;
      await connection.done;
    });

    test('that is not JSON is skipped and the next one arrives', () async {
      final next = connection.notifications.first;

      process.sendRaw(<int>[
        ...ascii.encode('Content-Length: ${large.length}\r\n\r\n'),
        ...ascii.encode(large),
        ...note('next'),
      ]);

      expect((await next).method, 'next');
    });
  });
}

/// A process whose stdout is handled as it is added, like a pipe that reuses its buffer.
final class _SyncProcess implements LspProcess {
  final StreamController<List<int>> out = StreamController<List<int>>(sync: true);

  @override
  Stream<List<int>> get stdout => out.stream;

  @override
  void write(List<int> bytes) {}

  @override
  Future<int> get exitCode => Completer<int>().future;

  @override
  Future<void> stop() => out.close();
}
