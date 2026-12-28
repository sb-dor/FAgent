import 'dart:async';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/commit_creation/controller/commit_controller.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_commit_repository.dart';

void main() {
  late MemoryCommitRepository repository;
  late CommitController controller;

  setUp(() {
    repository = MemoryCommitRepository();
    controller = CommitController(repository: repository);
  });

  tearDown(() => controller.dispose());

  void commit() => controller.commit(
    '/p',
    projectId: 1,
    files: const <GitFile>[GitFile(path: 'a.txt', status: ' M')],
    message: 'm',
  );

  test('commits once, whatever is clicked meanwhile', () async {
    final gate = Completer<void>();
    repository.gate = gate.future;
    commit();
    await pumpEventQueue();
    expect(controller.state, const CommitState.inProgress('/p'));
    commit();
    controller.reset();
    gate.complete();
    await pumpEventQueue();
    expect(repository.commits, hasLength(1));
    expect(controller.state, const CommitState.completed('/p', 'a1b2c3d'));
    controller.reset();
    expect(controller.state, const CommitState.initial());
  });

  test('a failure stays until it is taken away', () async {
    repository.error = const GitFailedException('lint failed');
    commit();
    await pumpEventQueue();
    expect(
      controller.state,
      const CommitState.error('/p', error: GitFailedException('lint failed')),
    );
  });

  test('a cancelled commit is no failure', () async {
    repository.gate = Completer<void>().future;
    commit();
    await pumpEventQueue();
    controller.cancel();
    await pumpEventQueue();
    expect(controller.state, const CommitState.initial());
    expect(repository.commits, isEmpty);
  });
}
