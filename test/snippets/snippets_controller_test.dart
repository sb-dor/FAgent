import 'dart:async';
import 'dart:io';

import 'package:flutter_code_agent/snippets/controller/snippets_controller.dart';
import 'package:flutter_code_agent/snippets/models/snippet_file_reader.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_snippets_repository.dart';

void main() {
  late MemorySnippetsRepository repository;
  late SnippetsController controller;

  setUp(() {
    repository = MemorySnippetsRepository();
    controller = SnippetsController(repository: repository);
  });

  tearDown(() async {
    if (!controller.isDisposed) controller.dispose();
    await repository.dispose();
  });

  void fileIs(UserSnippets file) => repository.library.value = SnippetLibrary(file: file);

  test('the state of the file is unknown until the snippets are loaded', () async {
    final loading = repository.loading = Completer<void>();
    controller.load();
    await pumpEventQueue();
    expect(repository.loads, 1);
    expect(controller.state, const SnippetsState.initial());
    expect(controller.state.file, isNull);

    loading.complete();
    await pumpEventQueue();
    expect(controller.state, const SnippetsState.completed(file: UserSnippets$Missing()));
  });

  test('follows the file while it changes', () async {
    controller.load();
    await pumpEventQueue();

    fileIs(const UserSnippets$Loaded(12));
    expect(controller.state.file, const UserSnippets$Loaded(12));
    fileIs(const UserSnippets$Broken(14, SnippetFileProblem.missingComma));
    expect(controller.state.file, const UserSnippets$Broken(14, SnippetFileProblem.missingComma));
  });

  test('opens the file once however often it is asked meanwhile', () async {
    controller.load();
    await pumpEventQueue();
    final opening = repository.opening = Completer<void>();

    controller
      ..openUserFile()
      ..openUserFile();
    await pumpEventQueue();
    expect(repository.opened, 1);
    expect(controller.state, const SnippetsState.inProgress(file: UserSnippets$Missing()));

    // The repository creates the file before it opens it.
    fileIs(const UserSnippets$Loaded(0));
    expect(controller.state, const SnippetsState.inProgress(file: UserSnippets$Loaded(0)));

    opening.complete();
    await pumpEventQueue();
    expect(controller.state, const SnippetsState.completed(file: UserSnippets$Loaded(0)));
  });

  test('opens the file while the snippets are still being loaded', () async {
    repository.loading = Completer<void>();
    controller
      ..load()
      ..openUserFile();
    await pumpEventQueue();
    expect(repository.opened, 1);
  });

  test('a failure to open keeps the state of the file; the next attempt clears it', () async {
    fileIs(const UserSnippets$Loaded(3));
    controller.load();
    await pumpEventQueue();
    const error = ProcessException('open', <String>[], 'no app', 1);

    repository.openError = error;
    controller.openUserFile();
    await pumpEventQueue();
    expect(controller.state, const SnippetsState.error(file: UserSnippets$Loaded(3), error: error));

    repository.openError = null;
    controller.openUserFile();
    await pumpEventQueue();
    expect(controller.state, const SnippetsState.completed(file: UserSnippets$Loaded(3)));
  });

  test('a change of the file clears the failure to open it', () async {
    controller.load();
    await pumpEventQueue();
    repository.openError = const FileSystemException('denied');
    controller.openUserFile();
    await pumpEventQueue();
    expect(controller.state, isA<Snippets$ErrorState>());

    fileIs(const UserSnippets$Loaded(1));
    expect(controller.state, const SnippetsState.completed(file: UserSnippets$Loaded(1)));
  });

  test('a disposed controller does not follow the file any more', () async {
    final loading = repository.loading = Completer<void>();
    controller
      ..load()
      ..dispose();
    loading.complete();
    fileIs(const UserSnippets$Loaded(1));
    await pumpEventQueue();
    expect(controller.state, const SnippetsState.initial());
  });
}
