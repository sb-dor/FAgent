import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_code_agent/_core/dart_analysis/lsp_process.dart';
import 'package:l/l.dart';
import 'package:meta/meta.dart';

/// {@template lsp_notification}
/// A notification from the language server (`textDocument/publishDiagnostics`, `$/analyzerStatus`).
/// {@endtemplate}
@immutable
final class LspNotification {
  /// {@macro lsp_notification}
  const LspNotification(this.method, this.params);

  /// The LSP method.
  final String method;

  /// Its parameters as decoded JSON.
  final Object? params;
}

/// The server answered a request with an error.
final class LspRequestException implements Exception {
  /// Creates the exception.
  const LspRequestException(this.method, this.code, this.message);

  /// The request's method.
  final String method;

  /// The JSON-RPC error code.
  final int code;

  /// The server's message.
  final String message;

  @override
  String toString() => 'LspRequestException($method, $code: $message)';
}

/// The connection is closed: the server exited or [LspConnection.close] was called.
final class LspClosedException implements Exception {
  /// Creates the exception.
  const LspClosedException(this.method);

  /// The request that could not be answered.
  final String method;

  @override
  String toString() => 'LspClosedException($method)';
}

/// {@template lsp_connection}
/// JSON-RPC over the `Content-Length` framing of the Language Server Protocol, on an [LspProcess]:
/// requests with their answers, notifications both ways, and answers to the server's own requests.
/// Messages are handled in the order they arrived; one over [isolateOver] is decoded in another
/// isolate.
/// {@endtemplate}
final class LspConnection {
  /// {@macro lsp_connection}
  LspConnection(this._process) {
    _subscription = _process.stdout.listen(
      _onBytes,
      onError: (Object error, StackTrace stackTrace) =>
          l.w('LSP | stdout failed: $error', stackTrace),
      onDone: _onStdoutDone,
    );
  }

  static final RegExp _contentLength = RegExp(r'Content-Length:\s*(\d+)', caseSensitive: false);

  static final Converter<Object?, List<int>> _messageEncoder = JsonUtf8Encoder();

  /// A message body over this many bytes is decoded in another isolate.
  static const int isolateOver = 256 * 1024;

  final LspProcess _process;
  late final StreamSubscription<List<int>> _subscription;
  final StreamController<LspNotification> _notifications =
      StreamController<LspNotification>.broadcast();
  final Map<int, (String, Completer<Object?>)> _pending = <int, (String, Completer<Object?>)>{};
  final Completer<void> _done = Completer<void>();

  /// Bytes that end before a header does; empty while a body arrives.
  Uint8List _head = Uint8List(0);

  /// The parts of the body that arrives, joined once it is complete.
  final BytesBuilder _body = BytesBuilder(copy: false);

  /// Bytes of that body still to come; `0` before its header has.
  int _missing = 0;

  /// Bodies that wait for the one being decoded in another isolate.
  final Queue<Uint8List> _frames = Queue<Uint8List>();
  bool _decodingApart = false;
  bool _stdoutDone = false;
  int _nextId = 1;

  /// Nothing more can be written: [close] was called or stdout ended.
  bool _closed = false;

  /// [close] was called: what is still being decoded is dropped.
  bool _disposed = false;

  /// Answers a request of the server; by default `null`.
  FutureOr<Object?> Function(String method, Object? params) onServerRequest = _answerNull;

  static Object? _answerNull(String method, Object? params) => null;

  /// Sees a notification the moment it is read, before the answers that follow it; [notifications]
  /// delivers it later, after them.
  void Function(LspNotification notification) onNotification = _ignore;

  static void _ignore(LspNotification notification) {}

  /// The server's notifications.
  Stream<LspNotification> get notifications => _notifications.stream;

  /// Completes when the server's stdout ends.
  Future<void> get done => _done.future;

  /// Sends the request [method] and returns its result.
  ///
  /// Throws [LspRequestException] for an error answer, [TimeoutException] after [timeout] (never
  /// with a `null` one), and [LspClosedException] once the connection is closed.
  Future<Object?> request(
    String method,
    Object? params, {
    Duration? timeout = const Duration(seconds: 10),
  }) {
    if (_closed) return Future<Object?>.error(LspClosedException(method));
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = (method, completer);
    _write(<String, Object?>{'jsonrpc': '2.0', 'id': id, 'method': method, 'params': ?params});
    if (timeout == null) return completer.future;
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('LSP $method', timeout);
      },
    );
  }

  /// Sends the notification [method].
  void notify(String method, Object? params) {
    if (_closed) return;
    _write(<String, Object?>{'jsonrpc': '2.0', 'method': method, 'params': ?params});
  }

  void _write(Map<String, Object?> message) {
    final body = _messageEncoder.convert(message);
    final header = ascii.encode('Content-Length: ${body.length}\r\n\r\n');
    _process.write(
      Uint8List(header.length + body.length)
        ..setAll(0, header)
        ..setAll(header.length, body),
    );
  }

  void _onBytes(List<int> chunk) {
    var bytes = Uint8List.fromList(chunk);
    if (_missing > 0) {
      final taken = math.min(_missing, bytes.length);
      _body.add(Uint8List.sublistView(bytes, 0, taken));
      _missing -= taken;
      if (_missing > 0) return;
      _frames.add(_body.takeBytes());
      bytes = Uint8List.sublistView(bytes, taken);
    }
    _onHeads(bytes);
    _drain();
  }

  /// Handles what follows a frame, or [_head]: the whole frames in [rest] and the start of the next.
  void _onHeads(Uint8List rest) {
    final bytes = _head.isEmpty
        ? rest
        : (Uint8List(_head.length + rest.length)
            ..setAll(0, _head)
            ..setAll(_head.length, rest));
    // The blank line may have begun in what was there already.
    var from = math.max(0, _head.length - 3);
    var offset = 0;
    while (true) {
      final headerEnd = _headerEnd(bytes, from);
      if (headerEnd < 0) break;
      final header = ascii.decode(
        Uint8List.sublistView(bytes, offset, headerEnd),
        allowInvalid: true,
      );
      offset = from = headerEnd + 4;
      final match = _contentLength.firstMatch(header);
      // Not a frame: skip what came before the blank line and look for the next header.
      if (match == null) continue;
      final length = int.parse(match.group(1)!);
      if (bytes.length < offset + length) {
        _missing = offset + length - bytes.length;
        _body.add(Uint8List.sublistView(bytes, offset));
        _head = Uint8List(0);
        return;
      }
      _frames.add(Uint8List.sublistView(bytes, offset, offset + length));
      offset = from = offset + length;
    }
    _head = bytes.sublist(offset);
  }

  /// Handles the waiting bodies up to the next large one; ends the connection once stdout has
  /// ended and none is left.
  void _drain() {
    while (!_decodingApart && _frames.isNotEmpty) {
      final body = _frames.removeFirst();
      if (body.length > isolateOver) {
        _decodingApart = true;
        _handleApart(body).ignore();
      } else {
        try {
          _onMessage(_decode(body));
        } on FormatException catch (error) {
          l.w('LSP | not JSON: $error');
        }
      }
    }
    if (_stdoutDone && !_decodingApart) _finish();
  }

  Future<void> _handleApart(Uint8List body) async {
    try {
      final message = await _decodeInIsolate(body);
      if (!_disposed) _onMessage(message);
    } on Object catch (error, stackTrace) {
      l.w('LSP | a large message was not decoded: $error', stackTrace);
    }
    _decodingApart = false;
    if (!_disposed) _drain();
  }

  static Object? _decode(Uint8List body) => jsonDecode(utf8.decode(body, allowMalformed: true));

  // Static: the closure sent to the isolate must not take the connection with it.
  static Future<Object?> _decodeInIsolate(Uint8List body) => Isolate.run(() => _decode(body));

  /// Index of the `\r\n\r\n` that ends the header starting at [from]; `-1` when it has not arrived.
  static int _headerEnd(Uint8List bytes, int from) {
    for (var i = from; i + 3 < bytes.length; i++) {
      if (bytes[i] == 13 && bytes[i + 1] == 10 && bytes[i + 2] == 13 && bytes[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }

  void _onMessage(Object? decoded) {
    if (decoded is! Map<String, Object?>) return;
    final id = decoded['id'];
    final method = decoded['method'];
    if (method is String && id != null) {
      _answer(id, method, decoded['params']).ignore();
    } else if (method is String) {
      _notify(LspNotification(method, decoded['params']));
    } else if (id is int) {
      final pending = _pending.remove(id);
      if (pending == null) return;
      final (requested, completer) = pending;
      if (decoded['error'] case final Map<String, Object?> error) {
        completer.completeError(
          LspRequestException(requested, switch (error['code']) {
            final num code => code.toInt(),
            _ => 0,
          }, '${error['message'] ?? ''}'),
        );
      } else {
        completer.complete(decoded['result']);
      }
    }
  }

  void _notify(LspNotification notification) {
    try {
      onNotification(notification);
    } on Object catch (error, stackTrace) {
      l.w('LSP | handling ${notification.method} failed: $error', stackTrace);
    }
    if (!_notifications.isClosed) _notifications.add(notification);
  }

  Future<void> _answer(Object id, String method, Object? params) async {
    Object? result;
    try {
      result = await onServerRequest(method, params);
    } on Object catch (error, stackTrace) {
      l.w('LSP | answering $method failed: $error', stackTrace);
    }
    if (_closed) return;
    _write(<String, Object?>{'jsonrpc': '2.0', 'id': id, 'result': result});
  }

  void _onStdoutDone() {
    _closed = true;
    _stdoutDone = true;
    // What already arrived is delivered before the pending requests fail.
    _drain();
  }

  void _finish() {
    _fail();
    if (!_done.isCompleted) _done.complete();
  }

  void _fail() {
    _closed = true;
    for (final (method, completer) in _pending.values) {
      if (!completer.isCompleted) completer.completeError(LspClosedException(method));
    }
    _pending.clear();
  }

  /// Stops reading; pending requests fail with [LspClosedException]. The process is not stopped.
  Future<void> close() async {
    _disposed = true;
    _frames.clear();
    _fail();
    await _subscription.cancel();
    if (!_notifications.isClosed) await _notifications.close();
    if (!_done.isCompleted) _done.complete();
  }
}
