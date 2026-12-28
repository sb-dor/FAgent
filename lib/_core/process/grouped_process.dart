import 'dart:async';
import 'dart:collection';
import 'dart:io' as io;

import 'package:flutter_code_agent/_core/process/bounded_line_splitter.dart';
import 'package:l/l.dart';

/// {@template grouped_process}
/// A child process started in its own process group, so that stopping it also
/// stops everything it spawned — including background processes that were
/// re-parented to `launchd` (`dev-server &`).
///
/// Dart cannot `setpgid` a child, so the command runs as a background job of
/// `/bin/sh` with job control on (`set -m`): every job gets a new process group.
/// stdio passes through unchanged, and the shell exits with the job's status.
/// {@endtemplate}
final class GroupedProcess {
  GroupedProcess._(this._process, this.pgid, this.stderrLines);

  static const String _pgidMarker = '__FLUTTER_CODE_AGENT_PGID__';

  // "$0" "$@" keep every argument intact: nothing is re-parsed by the shell.
  // `set +m` right after the fork: the job already has its own group, and job
  // control off keeps "[1]+ Done" notifications out of the child's stderr.
  // `wait … 2>/dev/null` hides the shell's own "Terminated: 15" report; the
  // job's stderr is a separate descriptor and is not affected.
  static const String _script =
      r'set -m; "$0" "$@" & pid=$!; set +m; echo "__FLUTTER_CODE_AGENT_PGID__ $pid" >&2; '
      r'wait $pid 2>/dev/null';

  /// Starts [executable] with [arguments] in a new process group.
  ///
  /// [stderrLines] gets the child's stderr through [BoundedLineSplitter].
  static Future<GroupedProcess> start(
    String executable,
    List<String> arguments, {
    Map<String, String>? environment,
    String? workingDirectory,
    int maxStderrLineBytes = 2000,
    Duration startTimeout = const Duration(seconds: 10),
  }) async {
    final process = await io.Process.start(
      '/bin/sh',
      <String>['-c', _script, executable, ...arguments],
      environment: environment,
      includeParentEnvironment: environment == null,
      workingDirectory: workingDirectory,
    );
    final pgid = Completer<int>();
    final stderr = _EarlyLines();
    process.stderr
        .transform(BoundedLineSplitter(maxLineBytes: maxStderrLineBytes))
        .listen(
          (line) {
            if (!pgid.isCompleted && line.startsWith(_pgidMarker)) {
              final id = int.tryParse(line.substring(_pgidMarker.length).trim());
              if (id != null) return pgid.complete(id);
            }
            stderr.add(line);
          },
          onDone: () {
            if (!pgid.isCompleted)
              pgid.completeError(StateError('Process exited before reporting its group'));
            stderr.close();
          },
        );
    try {
      return GroupedProcess._(process, await pgid.future.timeout(startTimeout), stderr.stream);
    } on Object {
      process.kill(io.ProcessSignal.sigkill);
      rethrow;
    }
  }

  final io.Process _process;

  /// Process group id of the job (equals its pid).
  final int pgid;

  /// Child stderr, line by line (bounded, ANSI-stripped). Broadcast; the first listener also gets
  /// what was said before it came.
  final Stream<String> stderrLines;

  /// The child's stdin.
  io.IOSink get stdin => _process.stdin;

  /// The child's stdout, unchanged.
  Stream<List<int>> get stdout => _process.stdout;

  /// Exit code of the job.
  Future<int> get exitCode => _process.exitCode;

  /// Sends [signal] to every process in the group. Returns `false` when the
  /// group no longer exists.
  bool signalGroup(io.ProcessSignal signal) => io.Process.killPid(-pgid, signal);

  /// Whether any process of the group is still alive.
  ///
  /// Dart cannot send signal 0, so this probes with SIGCONT, which does
  /// nothing to a running process.
  bool get isGroupAlive => signalGroup(io.ProcessSignal.sigcont);

  /// Stops the job and everything in its group.
  ///
  /// Closes stdin and waits up to [exitAfterEof] for the job to exit by
  /// itself (tools that do not exit on EOF should pass a short value), then
  /// sends SIGTERM to the group and waits up to [gracePeriod] for **every**
  /// member to exit; survivors get SIGKILL. The group is signalled even after
  /// a clean exit: background processes the job left behind are still members.
  Future<void> stop({
    Duration exitAfterEof = const Duration(seconds: 5),
    Duration gracePeriod = const Duration(seconds: 5),
  }) async {
    try {
      await _process.stdin.close();
    } on Object catch (error) {
      l.v('GroupedProcess | stdin already closed: $error');
    }
    final exited = await _waitForExit(exitAfterEof);
    if (!signalGroup(io.ProcessSignal.sigterm)) {
      if (!exited) _process.kill(io.ProcessSignal.sigkill);
      return;
    }
    if (await _waitForGroupExit(gracePeriod)) return;
    if (signalGroup(io.ProcessSignal.sigkill)) {
      l.w(
        'GroupedProcess | group $pgid still alive ${gracePeriod.inMilliseconds} ms after SIGTERM, sent SIGKILL',
      );
    }
    await _waitForGroupExit(gracePeriod);
  }

  Future<bool> _waitForExit(Duration timeout) =>
      _process.exitCode.then((_) => true).timeout(timeout, onTimeout: () => false);

  Future<bool> _waitForGroupExit(Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (isGroupAlive) {
      if (DateTime.now().isAfter(deadline)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return true;
  }
}

/// A broadcast stream of lines that keeps the latest ones for its first listener.
final class _EarlyLines {
  static const int _maxKept = 1000;

  late final StreamController<String> _lines = StreamController<String>.broadcast(
    sync: true,
    onListen: _onListen,
  );
  final Queue<String> _kept = Queue<String>();
  bool _isKeeping = true;
  bool _isListened = false;
  bool _isClosed = false;

  Stream<String> get stream => _lines.stream;

  void add(String line) {
    if (!_isKeeping) return _lines.add(line);
    _kept.add(line);
    if (_kept.length > _maxKept) _kept.removeFirst();
  }

  void close() {
    _isClosed = true;
    if (!_isKeeping) _lines.close().ignore();
  }

  /// Not at once: whoever listens has no subscription yet.
  void _onListen() {
    if (_isListened) return;
    _isListened = true;
    scheduleMicrotask(() {
      _isKeeping = false;
      _kept
        ..forEach(_lines.add)
        ..clear();
      if (_isClosed) _lines.close().ignore();
    });
  }
}
