import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/power/system_power.dart';
import 'package:flutter_code_agent/_core/utils/follow_stream.dart';

/// The work of the agents and the sleep of the computer.
abstract interface class IKeepAwakeRepository {
  /// Status changes of every chat. Ends with the agents or when the subscription is cancelled.
  Stream<SessionStatusChange> statusChanges();

  /// Keeps the computer from going to sleep by itself, or lets it again.
  Future<void> setAwake({required bool isAwake});
}

/// [IKeepAwakeRepository] over the agents and the system.
final class KeepAwakeRepositoryImpl implements IKeepAwakeRepository {
  /// Creates the repository; [statusChanges] are those of the agent hub.
  KeepAwakeRepositoryImpl({
    required Stream<SessionStatusChange> statusChanges,
    required this._power,
  }) : _changes = statusChanges;

  final Stream<SessionStatusChange> _changes;
  final ISystemPower _power;

  @override
  Stream<SessionStatusChange> statusChanges() => followStream(_changes);

  @override
  Future<void> setAwake({required bool isAwake}) => _power.setAwake(isAwake: isAwake);
}
