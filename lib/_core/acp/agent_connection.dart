import 'dart:async';

import 'package:dart_acp_sdk/dart_acp_sdk.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_exceptions.dart';
import 'package:flutter_code_agent/_core/acp/agent_preflight.dart';
import 'package:flutter_code_agent/_core/acp/raw_acp_message.dart';
import 'package:flutter_code_agent/_core/process/bounded_line_splitter.dart';
import 'package:flutter_code_agent/_core/process/grouped_process.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:l/l.dart';

/// Answers `session/request_permission`. Must complete exactly once.
typedef AgentPermissionHandler = Future<RequestPermissionResponse> Function(
  AcpClientRequestContext<RequestPermissionRequest> context,
);

/// Answers `elicitation/create`: takes the raw params and returns the raw response. Must complete
/// exactly once.
typedef AgentQuestionHandler = Future<Map<String, Object?>> Function(
  AcpClientRequestContext<Map<String, Object?>> context,
);

/// `elicitation/create` with raw params: the journal and the form need them as they came, with
/// the `_meta` of the options, and a schema the SDK cannot decode still gets an answer.
const _questionMethod = AcpMethodDescriptor<Map<String, Object?>, Map<String, Object?>>(
  name: 'elicitation/create',
  dartName: 'elicitationCreate',
  protocol: AcpProtocolGeneration.v1,
  stability: AcpMethodStability.stable,
  direction: AcpMethodDirection.agentToClient,
  kind: AcpMethodKind.request,
  paramsDefinition: 'CreateElicitationRequest',
  paramsCodec: _JsonObjectCodec(),
  resultDefinition: 'CreateElicitationResponse',
  resultCodec: _JsonObjectCodec(),
  capabilityPath: 'clientCapabilities.elicitation',
);

/// The client → agent request [method] with raw params and a raw answer.
AcpMethodDescriptor<Map<String, Object?>, Map<String, Object?>> _rawRequest(String method) =>
    AcpMethodDescriptor<Map<String, Object?>, Map<String, Object?>>(
      name: method,
      dartName: method,
      protocol: AcpProtocolGeneration.v1,
      stability: AcpMethodStability.stable,
      direction: AcpMethodDirection.clientToAgent,
      kind: AcpMethodKind.request,
      // Any name but the SDK's custom-method marker: a standard method name is allowed.
      paramsDefinition: 'raw',
      resultDefinition: 'raw',
      paramsCodec: const _JsonObjectCodec(),
      resultCodec: const _JsonObjectCodec(),
    );

/// Sign-in state an agent reports in `_auth/status_update`: `kind` is `none`, `account`,
/// `api_key`, `external` or `gateway`; `label` is a human-readable summary such as
/// "ChatGPT Plus".
typedef AgentAuthStatus = ({String kind, String label});

/// Reads an `_auth/status_update` notification; `null` for any other message.
///
/// Drops everything but `kind` and `label` (the notification carries the account's email).
AgentAuthStatus? parseAuthStatusUpdate(RawAcpMessage message) {
  if (message.method != '_auth/status_update') return null;
  final status = message.params?['authStatus'];
  if (status is! Map<Object?, Object?>) return null;
  final kind = status['kind'];
  if (kind is! String) return null;
  return (
    kind: kind,
    label: switch (status['label']) {
      final String label => label,
      _ => '',
    },
  );
}

/// {@template agent_start_exception}
/// The agent process started but did not finish ACP initialization.
/// {@endtemplate}
final class AgentStartException implements Exception {
  /// {@macro agent_start_exception}
  const AgentStartException(this.message, {this.stderrTail = const <String>[]});

  /// What failed.
  final String message;

  /// Last stderr lines of the agent, for the error screen.
  final List<String> stderrTail;

  @override
  String toString() => 'AgentStartException: $message';
}

/// {@template agent_connection}
/// One running ACP agent process and its initialized client connection.
///
/// The process runs in its own process group ([GroupedProcess]). Every
/// incoming message is published on [incoming] as raw JSON before the SDK
/// decodes it, so the journal keeps messages the SDK does not understand.
/// {@endtemplate}
final class AgentConnection {
  AgentConnection._(
    this.definition,
    this._process,
    this._connection,
    this._incoming,
    this._stderr,
    this._watch,
    this._authStatusOf,
  );

  /// Client implementation sent in `initialize`.
  static final Implementation implementation = Implementation(
    name: 'flutter_code_agent',
    version: '0.1.0',
  );

  /// Starts [definition] and initializes ACP.
  ///
  /// Throws [AgentPreflightException] before spawning when the machine cannot
  /// run the agent, and [AgentStartException] when initialization fails or
  /// takes longer than [initializeTimeout] (the first `npx` run downloads the
  /// adapter, hence the long default). Completing [abort] while initializing stops
  /// the process and throws [AgentStartException] right away.
  static Future<AgentConnection> start({
    required AgentDefinition definition,
    required ShellEnvironment environment,
    required AgentPermissionHandler onPermissionRequest,
    String? workingDirectory,
    Duration initializeTimeout = const Duration(seconds: 120),
    Future<void>? abort,
  }) async {
    final executable = await AgentPreflight.check(definition, environment);
    final process = await GroupedProcess.start(
      executable,
      definition.arguments,
      environment: <String, String>{...environment.variables, ...definition.environment},
      workingDirectory: workingDirectory,
    );
    final stderr = RingBuffer<String>(500);
    process.stderrLines.listen((line) {
      stderr.add(line);
      l.v5('Agent ${definition.id} | stderr | $line');
    });

    final incoming = StreamController<RawAcpMessage>.broadcast(sync: true);
    final wire = ndJsonStream(
      output: AcpWritable<List<int>>.fromStreamSink(process.stdin),
      input: process.stdout,
    );
    final tapped = AcpDuplexStream<Object?>(
      readable: wire.readable.transform(
        StreamTransformer<Object?, Object?>.fromHandlers(
          handleData: (value, sink) {
            _publish(incoming, value);
            sink.add(value);
          },
          handleDone: (sink) {
            incoming.close();
            sink.close();
          },
        ),
      ),
      writable: wire.writable,
    );

    AgentConnection? started;
    final client =
        AcpClientApp.v1(
              implementation: implementation,
              capabilities: ClientCapabilities(
                fs: FileSystemCapabilities(readTextFile: false, writeTextFile: false),
                terminal: false,
                // Turns Claude's questions on (`AskUserQuestion`). Only forms: the app does not
                // open an address an agent sends.
                elicitation: ElicitationCapabilities(form: ElicitationFormCapabilities()),
                // The adapter advertises its login methods only to clients that
                // can run terminal auth; ClientCapabilities has no `auth` field.
                // `authStatus` makes codex-acp push `_auth/status_update` after
                // `initialize`.
                meta: AcpJsonObject.fromObject(<String, Object?>{
                  'terminal-auth': true,
                  'authStatus': <String, Object?>{},
                }),
              ),
            )
            // Not in stable ACP yet, so the SDK would not send it.
            .withProtocolDescriptors(<AcpMethodDescriptorBase>[_rawRequest('session/fork')])
            .onRequestPermission(onPermissionRequest)
            .onRequest(
              _questionMethod,
              (context) async =>
                  await started?.onQuestion?.call(context) ??
                  const <String, Object?>{'action': 'decline'},
            )
            // Updates are consumed raw from [incoming]; this only marks the
            // notification as handled.
            .onSessionUpdate((_) {});

    // The initialize response passes the tap before anyone else can listen. So does the
    // sign-in status codex-acp pushes right after it, which may arrive before this method
    // returns, so it is kept here.
    final initializeResult = Completer<Map<String, Object?>>();
    AgentAuthStatus? authStatus;
    // Cancelled in [close].
    // ignore: cancel_subscriptions
    final watch = incoming.stream.listen((message) {
      final result = message.result;
      if (!initializeResult.isCompleted && message.isResponse && result != null) {
        if (result.containsKey('agentCapabilities')) initializeResult.complete(result);
      }
      authStatus = parseAuthStatusUpdate(message) ?? authStatus;
    });
    final connection = AgentConnection._(
      definition,
      process,
      client.connect(tapped),
      incoming,
      stderr,
      watch,
      () => authStatus,
    );
    started = connection;
    unawaited(process.exitCode.then((_) => connection._alive = false));
    unawaited(
      connection._connection.closed.then(
        (_) => connection._alive = false,
        onError: (Object _) => connection._alive = false,
      ),
    );
    var settled = false;
    final aborted = Completer<void>();
    unawaited(aborted.future.then<void>((_) {}, onError: (Object _) {}));
    unawaited(
      abort?.then((_) {
        if (!settled) aborted.completeError(StateError('start aborted'));
      }),
    );
    try {
      await Future.any<void>(<Future<void>>[
        connection._connection.lifecycle.ready,
        process.exitCode.then<void>((code) => throw AgentExitedException(code)),
        aborted.future,
      ]).timeout(initializeTimeout);
      connection.initializeResult = initializeResult.isCompleted
          ? await initializeResult.future
          : const <String, Object?>{};
      return connection;
    } on Object catch (error) {
      await connection.close();
      throw AgentStartException(
        error is TimeoutException
            ? '${definition.displayName} did not initialize within ${initializeTimeout.inSeconds} s'
            : '${definition.displayName} failed to start: $error',
        stderrTail: stderr.items,
      );
    } finally {
      settled = true;
    }
  }

  static void _publish(StreamController<RawAcpMessage> incoming, Object? value) {
    if (incoming.isClosed) return;
    for (final item in value is List<Object?> ? value : <Object?>[value]) {
      if (item is Map<Object?, Object?>) incoming.add(RawAcpMessage(item.cast<String, Object?>()));
    }
  }

  /// The agent this connection runs.
  final AgentDefinition definition;

  /// Raw `initialize` result: `agentCapabilities`, `authMethods`, `agentInfo`.
  late final Map<String, Object?> initializeResult;

  /// Answers the agent's questions; set by the owner of the connection before the first session.
  /// While it is `null` every question is declined.
  AgentQuestionHandler? onQuestion;

  final GroupedProcess _process;
  final AcpClientConnection _connection;
  final StreamController<RawAcpMessage> _incoming;
  final RingBuffer<String> _stderr;
  final StreamSubscription<RawAcpMessage> _watch;
  final AgentAuthStatus? Function() _authStatusOf;

  /// The last `_auth/status_update` the agent pushed (codex-acp does after `initialize`, to
  /// clients that advertise `_meta.authStatus`), or `null` when it sent none yet.
  ///
  /// Only `kind` and `label` are kept: the notification also carries the account (the user's
  /// email), which the app must neither store nor log.
  AgentAuthStatus? get authStatus => _authStatusOf();

  /// Every incoming message, raw, in wire order. Broadcast; closes when the
  /// agent's stdout ends.
  Stream<RawAcpMessage> get incoming => _incoming.stream;

  /// Typed client → agent requests (`createSession`, `sendPrompt`, …).
  AcpClientContext get agent => _connection.agent;

  /// The agent takes a message into a running turn (`_session/steering`): the Claude and Codex
  /// adapters say so in the `_meta` of [initializeResult].
  bool get supportsSteering => switch (initializeResult['_meta']) {
    {'steering': {'supported': true}} => true,
    _ => false,
  };

  /// The agent copies a session with its context (`session/fork`).
  bool get supportsFork => switch (initializeResult['agentCapabilities']) {
    {'sessionCapabilities': {'fork': final Object? fork}} => fork != null,
    _ => false,
  };

  /// The agent keeps a list of its sessions (`session/list`) and opens them (`session/load`).
  bool get supportsSessionList => switch (initializeResult['agentCapabilities']) {
    {'loadSession': true, 'sessionCapabilities': {'list': final Object? list}} => list != null,
    _ => false,
  };

  /// Sends the client → agent request [method] with [params] as they are and returns the raw
  /// result: for params the SDK's request models drop (codex-acp's top-level `systemPrompt` of
  /// `session/new` and `session/load`). No capability check, unlike the typed requests.
  Future<Map<String, Object?>> requestRaw(String method, Map<String, Object?> params) =>
      _connection.agent.request(_rawRequest(method), params);

  /// Last stderr lines of the agent.
  List<String> get stderrTail => _stderr.items;

  /// Completes when the agent process exits.
  Future<int> get exitCode => _process.exitCode;

  bool _alive = true;

  /// `false` once the process exited or the connection closed.
  bool get isAlive => _alive;

  /// Closes the connection and stops the process group.
  ///
  /// The Claude adapter does not exit on stdin EOF (measured with 0.96.0) but
  /// shuts down cleanly on SIGTERM within a second, together with the MCP
  /// servers it started, so the EOF wait is short.
  Future<void> close({Duration gracePeriod = const Duration(seconds: 5)}) async {
    _alive = false;
    unawaited(_watch.cancel());
    _connection.close();
    await _process.stop(exitAfterEof: const Duration(milliseconds: 300), gracePeriod: gracePeriod);
  }
}

/// Passes a JSON object through unchanged; a `null` result decodes to an empty object.
final class _JsonObjectCodec implements AcpCodec<Map<String, Object?>> {
  const _JsonObjectCodec();

  @override
  Map<String, Object?> decode(Object? value) => switch (value) {
    final Map<Object?, Object?> map => map.cast<String, Object?>(),
    null => const <String, Object?>{},
    _ => throw FormatException('Expected a JSON object, got ${value.runtimeType}'),
  };

  @override
  Object? encode(Map<String, Object?> value) => value;
}
