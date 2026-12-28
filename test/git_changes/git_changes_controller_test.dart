import 'dart:async';

import 'package:flutter_code_agent/git_changes/controller/git_changes_controller.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_git_changes_repository.dart';

void main() {
  const a = GitChanges(root: '/a', files: <GitFile>[]);
  const b = GitChanges(root: '/b', files: <GitFile>[]);
  late MemoryGitChangesRepository repository;
  late GitChangesController controller;

  setUp(() {
    repository = MemoryGitChangesRepository(next: a);
    controller = GitChangesController(repository: repository);
  });

  tearDown(() => controller.dispose());

  test('reads the repository', () async {
    controller.load('/a');
    await pumpEventQueue();
    expect(controller.changes, same(a));
    expect(controller.isFor('/a'), isTrue);
  });

  test('of many loads at once only the first and the last run', () async {
    final gate = Completer<void>();
    repository.gate = gate.future;
    controller.load('/a');
    await pumpEventQueue();
    for (var i = 0; i < 5; i++) {
      controller.load('/a');
    }
    gate.complete();
    await pumpEventQueue();
    expect(repository.folders, hasLength(2));
    expect(controller.changes, same(a));
  });

  test('a late answer about the project before is dropped', () async {
    final gate = Completer<void>();
    repository.gate = gate.future;
    controller.load('/a');
    await pumpEventQueue();
    repository.next = b;
    controller.load('/b');
    gate.complete();
    final seen = <GitChanges?>[];
    controller.addListener(() => seen.add(controller.changes));
    await pumpEventQueue();
    expect(seen, <GitChanges?>[b]);
  });

  test('what is known stays while the same folder is read again', () async {
    controller.load('/a');
    await pumpEventQueue();
    controller.load('/a');
    expect(controller.changes, same(a));
    controller.load('/b');
    expect(controller.changes, isNull);
    await pumpEventQueue();
  });

  test('a failure is told, and the next load gets over it', () async {
    repository.error = Exception('no git');
    controller.load('/a');
    await pumpEventQueue();
    expect(controller.state, isA<GitChanges$ErrorState>());
    repository.error = null;
    controller.load('/a');
    await pumpEventQueue();
    expect(controller.changes, same(a));
  });

  test('clear forgets, also what is being read', () async {
    controller
      ..load('/a')
      ..clear();
    await pumpEventQueue();
    expect(controller.state, isA<GitChanges$InitialState>());
  });
}
