import 'package:flutter_code_agent/shell_command/controller/shell_command_controller.dart';
import 'package:flutter_code_agent/shell_command/controller/shell_command_registry.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_shell_command_repository.dart';

void main() {
  late MemoryShellCommandRepository repository;
  late ShellCommandRegistry registry;
  setUp(() {
    repository = MemoryShellCommandRepository();
    registry = ShellCommandRegistry(repository: repository);
  });

  test('a command goes on while its chat is not shown; the result waits, once', () async {
    registry.acquire(1).run('serve', folder: '/p');
    await pumpEventQueue();
    registry.release(1);
    expect(repository.runs.single.isStopped, isFalse);
    expect(registry.acquire(2).state, const ShellCommandState.initial());

    repository.runs.single.finish('up');
    await pumpEventQueue();
    final again = registry.acquire(1);
    expect((again.take() as ShellCommand$CompletedState).result.output, 'up');
    expect(again.take(), const ShellCommandState.initial());
  });

  test('tells which chats have a command that runs', () async {
    expect(registry.running, isEmpty);
    registry.acquire(1).run('serve', folder: '/p');
    registry.acquire(2);
    await pumpEventQueue();
    registry.release(1);
    expect(registry.running, <int>{1});
    repository.runs.single.finish('up');
    await pumpEventQueue();
    expect(registry.running, isEmpty);
  });

  test('without anything to keep it goes with its last holder', () async {
    final first = registry.acquire(1);
    expect(registry.acquire(1), same(first));
    registry.release(1);
    expect(first.isDisposed, isFalse);
    registry.release(1);
    expect(first.isDisposed, isTrue);
  });

  test('ends with a chat that is deleted', () async {
    registry.acquire(1).run('serve', folder: '/p');
    await pumpEventQueue();
    registry
      ..discard(1)
      ..release(1)
      ..discard(3);
    expect(repository.runs.single.isStopped, isTrue);
  });
}
