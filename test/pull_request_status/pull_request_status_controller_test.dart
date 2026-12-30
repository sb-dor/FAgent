import 'dart:async';

import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/pull_request_status/controller/pull_request_status_controller.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_pull_request_status_repository.dart';

void main() {
  final status = PullRequestStatus(
    number: 1,
    title: 'One',
    url: Uri.parse('https://github.com/a/b/pull/1'),
    state: PullRequestState.open,
  );
  GitChanges on(String branch) => GitChanges(root: '/p', branch: branch, files: const <GitFile>[]);

  late MemoryPullRequestStatusRepository repository;
  late PullRequestStatusController controller;

  setUp(() {
    repository = MemoryPullRequestStatusRepository(next: status);
    controller = PullRequestStatusController(repository: repository);
  });
  tearDown(() => controller.dispose());

  test('the request of the branch is known, that of another one is forgotten at once', () async {
    controller.load(on('a'));
    await pumpEventQueue();
    expect(controller.status, status);

    repository.next = null;
    controller.load(on('b'));
    expect(controller.status, isNull);
    await pumpEventQueue();
    expect(controller.status, isNull);
  });

  test('without an answer the known one stays', () async {
    controller.load(on('a'));
    await pumpEventQueue();
    repository.error = const FormatException();
    controller.load(on('a'));
    await pumpEventQueue();
    expect(controller.status, status);
  });

  test('only the last load is asked for', () async {
    final gate = Completer<void>();
    repository.gate = gate.future;
    controller
      ..load(on('a'))
      ..load(on('b'))
      ..load(on('c'));
    await pumpEventQueue();
    gate.complete();
    await pumpEventQueue();
    expect(repository.asked.last, 'c');
    expect(repository.asked, isNot(contains('b')));
    expect((controller.state as PullRequestStatus$CompletedState).branch, 'c');
  });

  test('clear forgets it, also one on its way', () async {
    final gate = Completer<void>();
    repository.gate = gate.future;
    controller.load(on('a'));
    await pumpEventQueue();
    controller.clear();
    gate.complete();
    await pumpEventQueue();
    expect(controller.state, const PullRequestStatusState.initial());
  });
}
