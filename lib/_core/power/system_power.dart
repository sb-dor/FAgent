import 'dart:io' as io;

/// The sleep of the computer.
abstract interface class ISystemPower {
  /// Keeps the computer from going to sleep by itself, or lets it again. The display may go off.
  Future<void> setAwake({required bool isAwake});
}

/// Starts a process, [io.Process.start] in the app.
typedef ProcessStarter = Future<io.Process> Function(String executable, List<String> arguments);

/// [ISystemPower] of macOS: `caffeinate`, which ends with the app whatever happens to it. Does
/// nothing on another system.
final class SystemPower implements ISystemPower {
  /// Creates it; [operatingSystem] is a value of `Platform.operatingSystem`.
  SystemPower({this._start = io.Process.start, String? operatingSystem})
    : _operatingSystem = operatingSystem ?? io.Platform.operatingSystem;

  final ProcessStarter _start;
  final String _operatingSystem;

  bool _isAwake = false;
  io.Process? _process;

  @override
  Future<void> setAwake({required bool isAwake}) async {
    if (isAwake == _isAwake || _operatingSystem != 'macos') return;
    _isAwake = isAwake;
    if (!isAwake) {
      _process?.kill();
      _process = null;
      return;
    }
    final io.Process process;
    try {
      process = await _start('/usr/bin/caffeinate', <String>['-i', '-w', '${io.pid}']);
    } on Object {
      _isAwake = false;
      rethrow;
    }
    // Not needed any more, or another one was started meanwhile.
    if (!_isAwake || _process != null) {
      process.kill();
      return;
    }
    _process = process;
  }
}
