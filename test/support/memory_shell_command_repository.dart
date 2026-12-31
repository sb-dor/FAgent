import 'dart:async';

import 'package:flutter_code_agent/shell_command/data/shell_command_repository.dart';
import 'package:flutter_code_agent/shell_command/models/shell_command_result.dart';

/// Commands that end when a test says so.
final class MemoryShellCommandRepository implements IShellCommandRepository {
  /// What was run, in order, with its folder.
  final List<(String, String)> commands = <(String, String)>[];

  /// The runs, in order.
  final List<MemoryShellCommandRun> runs = <MemoryShellCommandRun>[];

  /// Thrown by [start] when it is set.
  Exception? error;

  /// Holds [start] back when it is set.
  Future<void>? gate;

  @override
  Future<IShellCommandRun> start(String command, {required String folder}) async {
    commands.add((command, folder));
    await gate;
    if (error case final error?) throw error;
    final run = MemoryShellCommandRun(command);
    runs.add(run);
    return run;
  }

  @override
  Future<void> dispose() async {}
}

/// A command of [MemoryShellCommandRepository].
final class MemoryShellCommandRun implements IShellCommandRun {
  /// Creates the run.
  MemoryShellCommandRun(this.command);

  /// What runs.
  final String command;

  /// Whether it was stopped.
  bool isStopped = false;

  final Completer<ShellCommandResult> _result = Completer<ShellCommandResult>();

  /// Ends it with [output].
  void finish(String output, {int exitCode = 0}) =>
      _result.complete(ShellCommandResult(command: command, output: output, exitCode: exitCode));

  @override
  Future<ShellCommandResult> get result => _result.future;

  @override
  Future<void> stop() async {
    isStopped = true;
    if (_result.isCompleted) return;
    _result.complete(
      ShellCommandResult(command: command, output: '', end: ShellCommandEnd.stopped),
    );
  }
}
