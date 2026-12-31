import 'dart:async';

import 'package:flutter_code_agent/shell_command/controller/shell_command_controller.dart';
import 'package:flutter_code_agent/shell_command/models/shell_command_result.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_shell_command_repository.dart';

void main() {
  late MemoryShellCommandRepository repository;
  late ShellCommandController controller;
  setUp(() {
    repository = MemoryShellCommandRepository();
    controller = ShellCommandController(repository: repository);
  });

  test('one command at a time, its result at the end', () async {
    controller
      ..run('ls', folder: '/p')
      ..run('pwd', folder: '/p');
    await pumpEventQueue();
    expect(repository.commands, <(String, String)>[('ls', '/p')]);
    expect(controller.state, const ShellCommandState.inProgress('ls'));
    repository.runs.single.finish('a');
    await pumpEventQueue();
    expect((controller.state as ShellCommand$CompletedState).result.output, 'a');
    controller.run('pwd', folder: '/p');
    await pumpEventQueue();
    expect(repository.commands, hasLength(2));
    controller.dispose();
  });

  test('stopping gives a result; also while the command is being started', () async {
    final gate = Completer<void>();
    repository.gate = gate.future;
    controller.run('serve', folder: '/p');
    await pumpEventQueue();
    controller.stop();
    gate.complete();
    await pumpEventQueue();
    expect(repository.runs.single.isStopped, isTrue);
    final result = (controller.state as ShellCommand$CompletedState).result;
    expect(result.end, ShellCommandEnd.stopped);
    controller.dispose();
  });

  test('the command ends with the controller, also one that is being started', () async {
    controller.run('serve', folder: '/p');
    await pumpEventQueue();
    controller.dispose();
    expect(repository.runs.single.isStopped, isTrue);

    final gate = Completer<void>();
    repository.gate = gate.future;
    final other = ShellCommandController(repository: repository)..run('serve', folder: '/p');
    await pumpEventQueue();
    other.dispose();
    gate.complete();
    await pumpEventQueue();
    expect(repository.runs.last.isStopped, isTrue);
  });

  test('says when it could not be started', () async {
    repository.error = Exception('no');
    controller.run('ls', folder: '/gone');
    await pumpEventQueue();
    expect(controller.state, isA<ShellCommand$ErrorState>());
    controller.dispose();
  });
}
