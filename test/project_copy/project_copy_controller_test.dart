import 'dart:async';

import 'package:flutter_code_agent/project_copy/controller/project_copy_controller.dart';
import 'package:flutter_code_agent/project_copy/data/project_copy_repository.dart';
import 'package:flutter_code_agent/project_copy/models/chat_place.dart';
import 'package:flutter_code_agent/project_copy/models/project_copy_exception.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_project_copy_repository.dart';

void main() {
  late MemoryProjectCopyRepository repository;
  late ProjectCopyController controller;

  setUp(() {
    repository = MemoryProjectCopyRepository();
    controller = ProjectCopyController(repository: repository);
  });

  tearDown(() => controller.dispose());

  test('knows every chat it works for', () async {
    final first = Completer<MadeCopy>();
    final second = Completer<MadeCopy>();
    repository.makes[1] = () => first.future;
    repository.makes[2] = () => second.future;

    controller
      ..make(1)
      ..make(2);
    await pumpEventQueue();
    expect(controller.state.working, <int, CopyWork>{1: CopyWork.making, 2: CopyWork.making});

    first.complete((projectId: 10, warning: null));
    await pumpEventQueue();
    expect(controller.state.working, <int, CopyWork>{2: CopyWork.making});

    second.complete((projectId: 11, warning: null));
    await pumpEventQueue();
    expect(controller.state.working, isEmpty);
    expect(controller.state.notes, isEmpty);
  });

  test('a second click for the same chat does nothing', () async {
    repository.makes[1] = () => Completer<MadeCopy>().future;

    controller
      ..make(1)
      ..make(1)
      ..leave(1);
    await pumpEventQueue();

    expect(repository.calls, <String>['make 1']);
  });

  test('a failure and a warning are the note of their chat until the next try', () async {
    repository.makes[1] = () async => throw const NoCopyException(NoCopyReason.noGit);
    repository.makes[2] = () async => (projectId: 10, warning: 'no version of foo');

    controller
      ..make(1)
      ..make(2);
    await pumpEventQueue();

    expect(controller.state.notes[1]!.error, isA<NoCopyException>());
    expect(controller.state.notes[2]!.warning, 'no version of foo');
    expect(controller.state.working, isEmpty);

    controller.dismiss(2);
    expect(controller.state.notes.keys, <int>[1]);

    repository.makes[1] = () async => (projectId: 11, warning: null);
    controller.make(1);
    await pumpEventQueue();
    expect(controller.state.notes, isEmpty);
  });

  test('leaves the copy', () async {
    controller.leave(1);
    await pumpEventQueue();

    expect(repository.calls, <String>['leave 1']);
    expect(controller.state.working, isEmpty);
  });

  test('a branch that cannot be named does not hold the message', () async {
    repository.nameError = Exception('git');

    await controller.nameBranch(10, 'Fix it');

    expect(repository.calls, <String>['name 10 Fix it']);
    expect(controller.state.notes, isEmpty);
  });
}
