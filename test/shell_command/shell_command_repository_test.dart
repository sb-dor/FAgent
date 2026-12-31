import 'dart:io';

import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/shell_command/data/shell_command_repository.dart';
import 'package:flutter_code_agent/shell_command/models/shell_command_result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Whether the process [pid] is gone. A killed one can still be found until the system has cleaned
/// up after it, which takes a while on a busy machine.
Future<bool> _ends(int pid) async {
  for (var i = 0; i < 500; i++) {
    if (!Process.killPid(pid, ProcessSignal.sigcont)) return true;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return false;
}

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('shell_command'));
  tearDown(() => folder.deleteSync(recursive: true));

  ShellCommandRepositoryImpl repository({Duration timeout = const Duration(minutes: 1)}) =>
      ShellCommandRepositoryImpl(
        environment: const ShellEnvironment(<String, String>{
          'PATH': '/usr/bin:/bin',
          'SHELL': '/bin/sh',
          'WHO': 'me',
        }),
        timeout: timeout,
      );

  Future<ShellCommandResult> run(String command) async =>
      (await repository().start(command, folder: folder.path)).result;

  test('runs in the folder with the environment of the user, both outputs in order', () async {
    File(p.join(folder.path, 'a.txt')).createSync();
    final result = await run(r'ls | cat; echo "$WHO" >&2; echo done; exit 3');
    expect(result.output, 'a.txt\nme\ndone');
    expect((result.exitCode, result.end, result.isCut), (3, ShellCommandEnd.exited, false));
  });

  test('a program that asks gets no answer instead of waiting', () async {
    final result = await run(r'read answer; echo "got:$answer"');
    expect(result.output, 'got:');
  });

  test('keeps the end of a long output', () async {
    final lines = await run(r'i=0; while [ $i -lt 300 ]; do echo "l$i"; i=$((i+1)); done');
    expect(lines.isCut, isTrue);
    expect(lines.output.split('\n'), hasLength(200));
    expect(lines.output, endsWith('l299'));

    final wide = await run(r"i=0; while [ $i -lt 40 ]; do printf '%01000d\n' $i; i=$((i+1)); done");
    expect(wide.isCut, isTrue);
    expect(wide.output.length, lessThanOrEqualTo(16 * 1024));
    expect(wide.output, endsWith('39'));
  });

  test('keeps the end of a long line too', () async {
    final result = await run("echo first; printf '%09000d' 7; printf '%020000d end' 8");
    expect(result.isCut, isTrue);
    expect(result.output.length, lessThanOrEqualTo(16 * 1024));
    expect(result.output, endsWith('008 end'));

    final short = await run(r"echo first; printf '%09000d\n' 7");
    expect((short.isCut, short.output.length), (false, 9006));
  });

  test('a line that is drawn over counts as it is at last, however often', () async {
    final result = await run(
      r'echo first; i=0; while [ $i -lt 3000 ]; do printf "\r+$i: running"; i=$((i+1)); done; '
      r'printf "\r+60: All passed!\r\033[K"; echo; printf "a\r\nb\r\n"',
    );
    expect(result.output, 'first\n+60: All passed!\na\nb');
    expect(result.isCut, isFalse);
  });

  test('colours are left out, of a line drawn over itself its last state stays', () async {
    final result = await run(r"printf '\033[31mred\033[0m\n10%%\r50%%\r100%%\r\nend\n'");
    expect(result.output, 'red\n100%\nend');
  });

  test('stopping ends what the command started too', () async {
    final run = await repository().start(r'sleep 60 & echo $! > pid; wait', folder: folder.path);
    final file = File(p.join(folder.path, 'pid'));
    while (!file.existsSync() || file.readAsStringSync().trim().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final child = int.parse(file.readAsStringSync().trim());
    await run.stop();
    expect((await run.result).end, ShellCommandEnd.stopped);
    expect(await _ends(child), isTrue);
  });

  test('what it leaves behind is ended with it', () async {
    final result = await run(r'sleep 60 & echo $!');
    expect(await _ends(int.parse(result.output)), isTrue);
    expect(result.exitCode, 0);
  });

  test('is ended when it takes too long', () async {
    final run = await repository(timeout: const Duration(milliseconds: 300))
        .start('echo started; sleep 60', folder: folder.path);
    final result = await run.result;
    expect((result.end, result.output), (ShellCommandEnd.timedOut, 'started'));
  });

  test('the commands end with the app', () async {
    final commands = repository();
    final run = await commands.start(r'sleep 60 & echo $! > pid; wait', folder: folder.path);
    final file = File(p.join(folder.path, 'pid'));
    while (!file.existsSync() || file.readAsStringSync().trim().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await commands.dispose();
    final child = int.parse(file.readAsStringSync().trim());
    expect(await _ends(child), isTrue);
    expect((await run.result).end, ShellCommandEnd.stopped);
  });

  test('a folder that is gone is an error', () async {
    await expectLater(
      repository().start('ls', folder: p.join(folder.path, 'gone')),
      throwsA(isA<ProcessException>()),
    );
  });
}
