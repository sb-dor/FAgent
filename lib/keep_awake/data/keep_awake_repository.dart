import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/power/system_power.dart';
import 'package:flutter_code_agent/_core/utils/follow_stream.dart';

/// The work of the agents and the sleep of the computer.
abstract interface class IKeepAwakeRepository {
  /// Status changes of every chat. Ends with the agents or when the subscription is cancelled.
  Stream<SessionStatusChange> statusChanges();

  /// Whether some chat waits for a limit of the plan and goes on by itself soon: now, then with
  /// every change. Ends when the subscription is cancelled.
  Stream<bool> waiting();

  /// Keeps the computer from going to sleep by itself, or lets it again.
  Future<void> setAwake({required bool isAwake});
}

/// [IKeepAwakeRepository] over the agents and the system.
final class KeepAwakeRepositoryImpl implements IKeepAwakeRepository {
  /// Creates the repository; [statusChanges] are those of the agent hub, [isWaiting] is what the
  /// message queues say.
  KeepAwakeRepositoryImpl({
    required Stream<SessionStatusChange> statusChanges,
    required this._isWaiting,
    required this._power,
  }) : _changes = statusChanges;

  final Stream<SessionStatusChange> _changes;
  final ValueListenable<bool> _isWaiting;
  final ISystemPower _power;

  @override
  Stream<SessionStatusChange> statusChanges() => followStream(_changes);

  @override
  Stream<bool> waiting() {
    final controller = StreamController<bool>();
    void emit() => controller.add(_isWaiting.value);
    controller
      ..onListen = () {
        _isWaiting.addListener(emit);
        emit();
      }
      ..onCancel = () {
        _isWaiting.removeListener(emit);
        return controller.close();
      };
    return controller.stream;
  }

  @override
  Future<void> setAwake({required bool isAwake}) => _power.setAwake(isAwake: isAwake);
}
