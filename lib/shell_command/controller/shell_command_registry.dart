import 'package:flutter_code_agent/shell_command/controller/shell_command_controller.dart';
import 'package:flutter_code_agent/shell_command/data/shell_command_repository.dart';

/// {@template shell_command_registry}
/// The commands of the chats, one [ShellCommandController] per chat.
///
/// A command outlives the widget of its chat, so the user can look at another chat meanwhile; its
/// result waits until the chat is shown again and takes it.
/// {@endtemplate}
final class ShellCommandRegistry {
  /// {@macro shell_command_registry}
  ShellCommandRegistry({required this._repository});

  final IShellCommandRepository _repository;
  final Map<int, ShellCommandController> _commands = <int, ShellCommandController>{};
  final Map<int, int> _holders = <int, int>{};

  /// The chats whose command still runs.
  Set<int> get running => <int>{
    for (final MapEntry(:key, :value) in _commands.entries)
      if (value.state is ShellCommand$InProgressState) key,
  };

  /// The command of chat [sessionId]; [release] it when the chat is no longer shown.
  ShellCommandController acquire(int sessionId) {
    _holders.update(sessionId, (count) => count + 1, ifAbsent: () => 1);
    return _commands[sessionId] ??= ShellCommandController(repository: _repository);
  }

  /// The chat [sessionId] is no longer shown.
  void release(int sessionId) {
    final count = (_holders[sessionId] ?? 0) - 1;
    if (count > 0) {
      _holders[sessionId] = count;
      return;
    }
    _holders.remove(sessionId);
    if (_commands[sessionId]?.state is ShellCommand$InitialState) discard(sessionId);
  }

  /// Ends the command of chat [sessionId], which is gone, and forgets its result.
  void discard(int sessionId) => _commands.remove(sessionId)?.dispose();
}
