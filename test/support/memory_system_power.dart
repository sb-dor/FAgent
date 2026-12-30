import 'package:flutter_code_agent/_core/power/system_power.dart';

/// An [ISystemPower] that remembers what it was asked for.
final class MemorySystemPower implements ISystemPower {
  /// Every request, in order.
  final List<bool> asked = <bool>[];

  /// Thrown while set.
  Exception? error;

  @override
  Future<void> setAwake({required bool isAwake}) async {
    if (error case final Exception error) throw error;
    asked.add(isAwake);
  }
}
