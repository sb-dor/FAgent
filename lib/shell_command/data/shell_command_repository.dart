import 'dart:async';
import 'dart:collection';

import 'package:flutter_code_agent/_core/process/bounded_line_splitter.dart';
import 'package:flutter_code_agent/_core/process/grouped_process.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/shell_command/models/shell_command_result.dart';

/// A command that runs.
abstract interface class IShellCommandRun {
  /// What it printed, once it ended.
  Future<ShellCommandResult> get result;

  /// Ends it and everything it started.
  Future<void> stop();
}

/// Runs the commands of the user.
abstract interface class IShellCommandRepository {
  /// Starts [command] in [folder]. Throws when it cannot be started.
  Future<IShellCommandRun> start(String command, {required String folder});

  /// Ends every command that runs.
  Future<void> dispose();
}

/// [IShellCommandRepository] with the shell of the user.
final class ShellCommandRepositoryImpl implements IShellCommandRepository {
  /// Creates the repository; a command is ended after [timeout].
  ShellCommandRepositoryImpl({
    required this._environment,
    this._timeout = const Duration(minutes: 10),
  });

  final ShellEnvironment _environment;
  final Duration _timeout;
  final Set<_ShellCommandRun> _runs = <_ShellCommandRun>{};

  @override
  Future<IShellCommandRun> start(String command, {required String folder}) async {
    final process = await GroupedProcess.start(
      '/bin/sh',
      <String>[
        '-c',
        // One pipe for both outputs keeps their order.
        r'exec "$0" -c "$1" 2>&1',
        _environment.variables['SHELL'] ?? '/bin/sh',
        command,
      ],
      environment: _environment.variables,
      workingDirectory: folder,
    );
    // There is no terminal to answer from: a program that asks sees the end of its input.
    process.stdin.close().ignore();
    final run = _ShellCommandRun(command, process, _timeout);
    _runs.add(run);
    run.result.whenComplete(() => _runs.remove(run)).ignore();
    return run;
  }

  @override
  Future<void> dispose() => Future.wait<void>(<Future<void>>[for (final run in _runs) run.stop()]);
}

final class _ShellCommandRun implements IShellCommandRun {
  _ShellCommandRun(this._command, this._process, Duration timeout) {
    final printed = Completer<void>();
    _process.stdout
        .transform(const BoundedLineSplitter())
        .listen(_tail.add, onDone: printed.complete, onError: (Object _) {});
    final limit = Timer(timeout, () => _finish(ShellCommandEnd.timedOut));
    result = _process.exitCode.then((exitCode) async {
      limit.cancel();
      // A program it left behind holds the pipe open.
      await _process.stop(exitAfterEof: Duration.zero, gracePeriod: _grace);
      await printed.future.timeout(_grace, onTimeout: () {});
      final end = _end ?? ShellCommandEnd.exited;
      return ShellCommandResult(
        command: _command,
        output: _tail.text,
        isCut: _tail.isCut,
        exitCode: end == ShellCommandEnd.exited ? exitCode : null,
        end: end,
      );
    });
  }

  static const Duration _grace = Duration(seconds: 2);

  final String _command;
  final GroupedProcess _process;
  final _Tail _tail = _Tail();
  ShellCommandEnd? _end;

  @override
  late final Future<ShellCommandResult> result;

  @override
  Future<void> stop() => _finish(ShellCommandEnd.stopped);

  Future<void> _finish(ShellCommandEnd end) {
    _end ??= end;
    return _process.stop(exitAfterEof: Duration.zero, gracePeriod: _grace);
  }
}

/// The end of an output, however long that is.
final class _Tail {
  static const int _maxLines = 200;
  static const int _maxLength = 16 * 1024;

  final Queue<String> _lines = Queue<String>();
  int _length = 0;
  bool isCut = false;

  String get text => _lines.join('\n');

  void add(String line) {
    // A progress bar draws over its line: what stood there last is what one sees.
    final shown = line.contains('\r')
        ? line.split('\r').lastWhere((part) => part.trim().isNotEmpty, orElse: () => '')
        : line;
    _lines.add(shown);
    _length += shown.length + 1;
    while (_lines.length > _maxLines || _length > _maxLength) {
      _length -= _lines.removeFirst().length + 1;
      isCut = true;
    }
  }
}
