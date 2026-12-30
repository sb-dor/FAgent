import 'dart:io' as io;

import 'package:flutter_code_agent/_core/power/system_power.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// Real processes that would run for a minute, in place of `caffeinate`.
  final started = <io.Process>[];
  final commands = <List<String>>[];

  setUp(() {
    started.clear();
    commands.clear();
  });
  tearDown(() {
    for (final process in started) {
      process.kill();
    }
  });

  Future<io.Process> start(String executable, List<String> arguments) async {
    commands.add(<String>[executable, ...arguments]);
    final process = await io.Process.start('sleep', <String>['60']);
    started.add(process);
    return process;
  }

  Future<void> ended(io.Process process) =>
      process.exitCode.timeout(const Duration(seconds: 5)).then((_) {});

  test('one process while awake, tied to the app; none after', () async {
    final power = SystemPower(start: start, operatingSystem: 'macos');
    await power.setAwake(isAwake: true);
    await power.setAwake(isAwake: true);
    expect(commands, <List<String>>[
      <String>['/usr/bin/caffeinate', '-i', '-w', '${io.pid}'],
    ]);
    await power.setAwake(isAwake: false);
    await ended(started.single);
  });

  test('let go before the process has started, it does not stay', () async {
    final power = SystemPower(start: start, operatingSystem: 'macos');
    final starting = power.setAwake(isAwake: true);
    await power.setAwake(isAwake: false);
    await starting;
    await ended(started.single);
  });

  test('a start that failed can be tried again', () async {
    var fails = true;
    final power = SystemPower(
      start: (executable, arguments) => fails
          ? throw const io.ProcessException('caffeinate', <String>[])
          : start(executable, arguments),
      operatingSystem: 'macos',
    );
    await expectLater(power.setAwake(isAwake: true), throwsA(isA<io.ProcessException>()));
    fails = false;
    await power.setAwake(isAwake: true);
    expect(started, hasLength(1));
  });

  test('nothing on another system', () async {
    final power = SystemPower(start: start, operatingSystem: 'linux');
    await power.setAwake(isAwake: true);
    expect(commands, isEmpty);
  });
}
