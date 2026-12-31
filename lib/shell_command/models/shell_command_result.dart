import 'package:flutter_code_agent/_core/utils/code_fence.dart';
import 'package:meta/meta.dart';

/// How a command came to its end.
enum ShellCommandEnd {
  /// By itself.
  exited,

  /// The user stopped it.
  stopped,

  /// It took too long.
  timedOut,
}

/// {@template shell_command_result}
/// What a command of the user printed, and how it ended.
/// {@endtemplate}
@immutable
final class ShellCommandResult {
  /// {@macro shell_command_result}
  const ShellCommandResult({
    required this.command,
    required this.output,
    this.exitCode,
    this.isCut = false,
    this.end = ShellCommandEnd.exited,
  });

  /// What was run.
  final String command;

  /// Both of its outputs, or the end of them.
  final String output;

  /// Its exit code when it ended by itself.
  final int? exitCode;

  /// The beginning of the output is left out.
  final bool isCut;

  /// How it ended.
  final ShellCommandEnd end;

  /// The result as a block of a message. English, like everything the app writes to an agent.
  String forMessage() => fencedCode(
    <String>[
      '\$ $command',
      if (isCut) '[only the end of the output]',
      if (output.isNotEmpty) output,
      switch (end) {
        ShellCommandEnd.exited => '[exit code $exitCode]',
        ShellCommandEnd.stopped => '[stopped by the user]',
        ShellCommandEnd.timedOut => '[ended by the time limit]',
      },
    ].join('\n'),
    language: 'console',
  );
}
