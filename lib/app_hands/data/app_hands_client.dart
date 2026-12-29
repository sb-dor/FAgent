import 'dart:async';

import 'package:flutter_code_agent/app_hands/models/hands_failure.dart';
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

/// The library the programs run in. It sees all they need: the elements, the gestures, the text
/// fields and the scroll positions.
const String handsLibrary = 'package:flutter/src/widgets/editable_text.dart';

/// The library of the widget inspector, which gives the elements ids.
const String inspectorLibrary = 'package:flutter/src/widgets/widget_inspector.dart';

/// The kind of the event the app answers with.
const String handsEvent = 'flutter_code_agent.hands';

const String _inspectorExtension = 'ext.flutter.inspector.show';

/// An isolate of the app that has the widget inspector, and the libraries programs run in.
typedef AppIsolate = ({String id, String library, String inspector});

/// {@template app_hands_client}
/// Runs small programs in a debug app, over its VM service. Nothing is added to the app's code.
///
/// A program runs between two frames, in the zone of the app. Every failure is a [HandsFailure].
/// {@endtemplate}
final class AppHandsClient {
  /// {@macro app_hands_client}
  ///
  /// [close] disposes the service. A call the app does not answer within [timeout] fails; an app
  /// that is [starting] gets that long until it can be used.
  AppHandsClient.attach(
    this._service, {
    this.timeout = const Duration(seconds: 10),
    this.starting = const Duration(seconds: 15),
    this.stillness = const Duration(seconds: 2),
  }) {
    _events = _service.onExtensionEvent.listen(_onEvent);
    unawaited(_service.onDone.then((_) => close()));
  }

  /// {@macro app_hands_client}
  ///
  /// Connects to the VM service at [vmServiceUri].
  static Future<AppHandsClient> connect(Uri vmServiceUri) async =>
      AppHandsClient.attach(await vmServiceConnectUri(vmServiceUri.toString()));

  /// How long the app may take to answer.
  final Duration timeout;

  /// How long the app may take until it has the widget inspector, after a start or a hot restart.
  final Duration starting;

  /// How long a program waits for an app that moves; an animation may have no end.
  final Duration stillness;

  final VmService _service;
  late final StreamSubscription<Event> _events;
  final Map<String, _Waiting> _waiting = <String, _Waiting>{};
  Future<Success>? _listening;
  int _requests = 0;
  bool _closed = false;

  /// Whether the connection is gone.
  bool get isClosed => _closed;

  /// The isolate programs run in; ask again before every action, since a hot restart starts a new
  /// one.
  Future<AppIsolate> isolate() => _guarded(limit: starting + timeout, () async {
    final time = Stopwatch()..start();
    for (;;) {
      if (await _isolate() case final isolate?) return isolate;
      if (time.elapsed > starting) {
        throw const HandsFailure('The screen of the app can be used in a debug run only.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  });

  Future<AppIsolate?> _isolate() async {
    for (final ref in (await _service.getVM()).isolates ?? const <IsolateRef>[]) {
      final id = ref.id;
      if (id == null) continue;
      final Isolate isolate;
      try {
        isolate = await _service.getIsolate(id);
      } on SentinelException {
        continue; // It exited in the meantime.
      }
      if (!(isolate.extensionRPCs?.contains(_inspectorExtension) ?? false)) continue;
      if (isolate.pauseEvent?.kind?.startsWith('Pause') ?? false) {
        throw const HandsFailure(
          'The app is paused in the debugger. It has to run on before it can be used.',
        );
      }
      String? library(String uri) =>
          isolate.libraries?.where((library) => library.uri == uri).firstOrNull?.id;
      final hands = library(handsLibrary);
      final inspector = library(inspectorLibrary);
      if (hands != null && inspector != null) {
        return (id: id, library: hands, inspector: inspector);
      }
    }
    return null;
  }

  /// Runs [program], the body of a function, in [isolate] once the app is still, and returns what it
  /// answers. The program calls `answer` with a JSON map, once. `tools` has the app's
  /// `WidgetInspectorService` and the function that says whether the project created a widget, and
  /// `still` calls a function once the app has nothing to draw.
  ///
  /// With [settle] it also waits until the app is still after the answer; an app that went away by
  /// then is no failure, since the program did its work. [work] is the time the program itself may
  /// take.
  ///
  /// The app watches itself for all that: one evaluation takes a web app half a second and more.
  Future<Map<String, Object?>> run(
    AppIsolate isolate,
    String program, {
    bool settle = false,
    Duration work = Duration.zero,
  }) => _guarded(limit: timeout + work + _late + (settle ? stillness : Duration.zero), () async {
    final time = Stopwatch()..start();
    await (_listening ??= _service.streamListen(EventStreams.kExtension));
    final tools = await _evaluate(
      isolate.id,
      isolate.inspector,
      '<Object>[WidgetInspectorService.instance, debugIsLocalCreationLocation, Stopwatch()..start()]',
    );
    // The program must not act once the agent was told that the call failed.
    final left = timeout - time.elapsed;
    if (left <= Duration.zero) throw TimeoutException('The app was busy');
    final request = '${++_requests}';
    final waiting = _waiting[request] = _Waiting();
    try {
      await _evaluate(
        isolate.id,
        isolate.library,
        _wrap(program, request, left: left, settle: settle),
        scope: <String, String>{'tools': tools.id!},
      );
      final data = await waiting.answer.future;
      if (data['error'] case final Object error) throw HandsFailure('The app failed: $error');
      if (settle) {
        await waiting.still.future.timeout(stillness + _late, onTimeout: () => null);
      }
      return data;
    } finally {
      _waiting.remove(request);
    }
  });

  /// Closes the connection; a call that waits fails. Calling it again does nothing.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final waiting in _waiting.values.toList()) {
      if (!waiting.answer.isCompleted) waiting.answer.completeError(_gone);
      if (!waiting.still.isCompleted) waiting.still.complete();
    }
    await _events.cancel();
    await _service.dispose();
  }

  static const HandsFailure _gone = HandsFailure('The connection to the app was lost.');

  /// How long an answer may be on its way.
  static const Duration _late = Duration(milliseconds: 500);

  /// The work happens after a frame, in a microtask: between two frames, in the app's own zone. The
  /// frame is forced, so it comes also when nothing moves. An app that was held up for longer than
  /// what is [left] of the [timeout] does nothing: the agent was already told that it failed. The
  /// app's own watch says so, since the clock of a phone may differ.
  String _wrap(String program, String request, {required Duration left, required bool settle}) =>
      '''
(() {
  final binding = WidgetsBinding.instance;
  void post(Map<String, Object?> data) =>
      binding.postEvent('$handsEvent', <String, Object?>{'request': '$request', ...data});
  void still(void Function() next) {
    final waited = Stopwatch()..start();
    var quiet = 0;
    void look(Object? _) {
      final moves = binding.hasScheduledFrame ||
          binding.framesEnabled && binding.transientCallbackCount > 0;
      quiet = moves ? 0 : quiet + 1;
      if (quiet < 2 && waited.elapsedMilliseconds < ${stillness.inMilliseconds}) {
        Future<void>.delayed(const Duration(milliseconds: 50)).then(look);
        return;
      }
      try {
        next();
      } catch (error) {
        post({'error': '\$error'});
      }
    }
    // Nothing is drawn by itself in a window that is covered, and its animations stand still.
    if (!binding.framesEnabled) binding.scheduleForcedFrame();
    look(null);
  }
  void answer(Map<String, Object?> data) {
    post(data);
    if ($settle) {
      Future<void>.delayed(const Duration(milliseconds: 50))
          .then((_) => still(() => post({'still': true})));
    }
  }
  still(() => binding
    ..addPostFrameCallback((_) => scheduleMicrotask(() {
      if (tools[2].elapsedMilliseconds > ${left.inMilliseconds}) return;
      try {
        $program
      } catch (error) {
        post({'error': '\$error'});
      }
    }))
    ..scheduleForcedFrame());
  return 'sent';
})()
''';

  Future<InstanceRef> _evaluate(
    String isolateId,
    String libraryId,
    String expression, {
    Map<String, String>? scope,
  }) async {
    final result = await _service.evaluate(
      isolateId,
      libraryId,
      expression,
      scope: scope,
      disableBreakpoints: true,
    );
    return switch (result) {
      final InstanceRef value => value,
      ErrorRef(:final message) => throw HandsFailure('The app failed: $message'),
      _ => throw HandsFailure('The app failed: $result'),
    };
  }

  void _onEvent(Event event) {
    if (event.extensionKind != handsEvent) return;
    final data = event.extensionData?.data;
    final waiting = _waiting[data?['request']];
    if (data == null || waiting == null) return;
    final completer = data['still'] == true ? waiting.still : waiting.answer;
    if (!completer.isCompleted) completer.complete(data);
  }

  Future<T> _guarded<T>(Future<T> Function() call, {Duration? limit}) async {
    if (_closed) throw _gone;
    try {
      return await call().timeout(limit ?? timeout);
    } on TimeoutException {
      throw const HandsFailure(
        'The app did not answer. It may be busy, or in the background on a phone.',
      );
    } on SentinelException {
      throw const HandsFailure('The app was restarted meanwhile. Call ui_elements again.');
    } on RPCError catch (error) {
      throw _closed ? _gone : HandsFailure('The app failed: ${error.details ?? error.message}');
    }
  }
}

/// A program that did not answer yet, or whose app still moves.
final class _Waiting {
  _Waiting() {
    // `close` may fail it before anyone waits for it.
    answer.future.ignore();
  }

  final Completer<Map<String, Object?>> answer = Completer<Map<String, Object?>>();
  final Completer<Map<String, Object?>?> still = Completer<Map<String, Object?>?>();
}
