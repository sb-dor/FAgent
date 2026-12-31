import 'package:control/control.dart';
import 'package:flutter_code_agent/shell_command/data/shell_command_repository.dart';
import 'package:flutter_code_agent/shell_command/models/shell_command_result.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'shell_command_controller.freezed.dart';

/// The command the user runs from the message field.
@freezed
sealed class ShellCommandState with _$ShellCommandState {
  /// Nothing was run yet.
  const factory ShellCommandState.initial() = ShellCommand$InitialState;

  /// [command] runs.
  const factory ShellCommandState.inProgress(String command) = ShellCommand$InProgressState;

  /// It ended, however that was.
  const factory ShellCommandState.completed(ShellCommandResult result) =
      ShellCommand$CompletedState;

  /// [command] could not be started, because of [error].
  const factory ShellCommandState.error(String command, Object error) = ShellCommand$ErrorState;
}

/// Runs one command at a time; it ends with the controller.
final class ShellCommandController extends StateController<ShellCommandState>
    with DroppableControllerHandler {
  /// Creates the controller.
  ShellCommandController({
    required this._repository,
    super.initialState = const ShellCommandState.initial(),
  });

  final IShellCommandRepository _repository;
  IShellCommandRun? _run;
  bool _isStopped = false;

  /// Runs [command] in [folder].
  void run(String command, {required String folder}) => handle(
    () async {
      _isStopped = false;
      setState(ShellCommandState.inProgress(command));
      final run = _run = await _repository.start(command, folder: folder);
      // Stopped, or the chat closed, while it was being started.
      if (_isStopped || isDisposed) run.stop().ignore();
      final result = await run.result;
      _run = null;
      setState(ShellCommandState.completed(result));
    },
    error: (error, stackTrace) async {
      _run = null;
      setState(ShellCommandState.error(command, error));
    },
  );

  /// Ends the running command; what it printed so far is its result.
  void stop() {
    if (state is! ShellCommand$InProgressState) return;
    _isStopped = true;
    _run?.stop().ignore();
  }

  /// How the last command ended, for the one who shows it: the state is as before a command then.
  /// While one runs nothing changes.
  ShellCommandState take() {
    final ended = state;
    if (ended is! ShellCommand$InProgressState) setState(const ShellCommandState.initial());
    return ended;
  }

  @override
  void dispose() {
    _run?.stop().ignore();
    super.dispose();
  }
}
