import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/keep_awake/data/keep_awake_repository.dart';
import 'package:l/l.dart';

/// The chats whose agent works, and whether the user wants the computer awake for them.
typedef KeepAwakeState = ({Set<int> working, bool isWanted});

/// Keeps the computer awake while an agent works.
///
/// An agent that waits for the user does not count: nothing goes on until they are back.
final class KeepAwakeController extends StateController<KeepAwakeState>
    with SequentialControllerHandler {
  /// Creates the controller.
  KeepAwakeController({
    required this._repository,
    super.initialState = (working: const <int>{}, isWanted: true),
  });

  final IKeepAwakeRepository _repository;
  StreamSubscription<SessionStatusChange>? _changes;

  /// What the system was asked for last.
  bool _isAwake = false;

  /// Starts listening to the chats.
  void watch() => handle(() async {
    await _changes?.cancel();
    _changes = _repository.statusChanges().listen(_onChange);
  });

  /// The user turned it on or off.
  void setWanted({required bool isWanted}) {
    if (isWanted == state.isWanted) return;
    setState((working: state.working, isWanted: isWanted));
    _apply();
  }

  void _onChange(SessionStatusChange change) {
    final isWorking = change.to.isBusy && change.to != SessionStatus.awaitingPermission;
    if (isWorking == state.working.contains(change.sessionId)) return;
    setState((
      working: <int>{
        ...state.working.where((id) => id != change.sessionId),
        if (isWorking) change.sessionId,
      },
      isWanted: state.isWanted,
    ));
    _apply();
  }

  void _apply() => handle(() async {
    final isAwake = state.isWanted && state.working.isNotEmpty;
    if (isAwake == _isAwake) return;
    await _repository.setAwake(isAwake: isAwake);
    _isAwake = isAwake;
  }, error: (error, stackTrace) async => l.w('Keep awake: $error', stackTrace));

  @override
  void dispose() {
    _changes?.cancel().ignore();
    _repository.setAwake(isAwake: false).ignore();
    super.dispose();
  }
}
