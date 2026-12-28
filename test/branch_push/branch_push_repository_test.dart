import 'dart:async';
import 'dart:io';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/branch_push/data/branch_push_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_repository.dart';

void main() {
  late TestRepository repo;
  late Directory bare;
  late GitOperations operations;
  late BranchPushRepositoryImpl repository;

  setUp(() {
    repo = TestRepository.create()..git(<String>['branch', '-M', 'main']);
    bare = Directory.systemTemp.createTempSync('branch_push_remote');
    Process.runSync('git', <String>['init', '-q', '--bare', '-b', 'main', bare.path]);
    repo
      ..git(<String>['remote', 'add', 'origin', bare.path])
      ..git(<String>['push', '-q', 'origin', 'main']);
    operations = GitOperations(environment: ShellEnvironment(Platform.environment));
    repository = BranchPushRepositoryImpl(operations: operations);
  });

  tearDown(() async {
    await operations.dispose();
    repo.delete();
    bare.deleteSync(recursive: true);
  });

  void change(String text) => repo
    ..write('dirty.txt', text)
    ..commit();

  String head(String ref) => repo.git(<String>['rev-parse', ref]).trim();
  String? remote(String branch) {
    final result = Process.runSync('git', <String>[
      '-C',
      bare.path,
      'rev-parse',
      '-q',
      '--verify',
      branch,
    ]);
    return result.exitCode == 0 ? '${result.stdout}'.trim() : null;
  }

  test('sends the commits', () async {
    change('v2\n');
    await repository.push(repo.root, remote: 'origin', branch: 'main', head: head('main'));
    expect(remote('main'), head('main'));
    expect(head('refs/remotes/origin/main'), head('main'));
  });

  test('a branch that follows main goes to its own name', () async {
    repo.git(<String>['switch', '-qc', 'feature/a', '--track', 'origin/main']);
    final main = remote('main');
    change('v2\n');
    await repository.push(
      repo.root,
      remote: 'origin',
      branch: 'feature/a',
      head: head('feature/a'),
    );
    expect(remote('main'), main);
    expect(remote('feature/a'), head('HEAD'));
    expect(repo.git(<String>['rev-parse', '--abbrev-ref', '@{upstream}']).trim(), 'origin/main');
  });

  test('a branch that follows nothing follows the pushed one', () async {
    repo.git(<String>['switch', '-qc', 'feature/b']);
    await repository.push(
      repo.root,
      remote: 'origin',
      branch: 'feature/b',
      head: head('feature/b'),
    );
    expect(
      repo.git(<String>['rev-parse', '--abbrev-ref', '@{upstream}']).trim(),
      'origin/feature/b',
    );
  });

  test('commits the user has not seen are not sent', () async {
    change('v2\n');
    final shown = head('main');
    change('v3\n');
    final before = remote('main');
    await expectLater(
      repository.push(repo.root, remote: 'origin', branch: 'main', head: shown),
      throwsA(isA<BranchMovedException>()),
    );
    expect(remote('main'), before);
  });

  test('settings of the user do not make it a forced push', () async {
    repo
      ..git(<String>['config', 'remote.origin.push', '+refs/heads/*:refs/heads/*'])
      ..git(<String>['config', 'push.default', 'matching']);
    change('v2\n');
    await repository.push(repo.root, remote: 'origin', branch: 'main', head: head('main'));
    final pushed = remote('main');
    repo
      ..git(<String>['reset', '-q', '--hard', 'HEAD~1'])
      ..write('dirty.txt', 'other\n')
      ..commit();
    await expectLater(
      repository.push(repo.root, remote: 'origin', branch: 'main', head: head('main')),
      throwsA(isA<GitFailedException>().having((e) => e.output, 'output', contains('rejected'))),
    );
    expect(remote('main'), pushed);
  });

  test('what a hook says is told', () async {
    repo
      ..write('.git/hooks/pre-push', '#!/bin/sh\necho "tests failed" >&2; exit 1\n')
      ..executable('.git/hooks/pre-push', on: true);
    change('v2\n');
    await expectLater(
      repository.push(repo.root, remote: 'origin', branch: 'main', head: head('main')),
      throwsA(
        isA<GitFailedException>().having((e) => e.output, 'output', contains('tests failed')),
      ),
    );
  });

  test('can be stopped', () async {
    repo
      ..write('.git/hooks/pre-push', '#!/bin/sh\ntouch started; sleep 60\n')
      ..executable('.git/hooks/pre-push', on: true);
    change('v2\n');
    final before = remote('main');
    final cancel = Completer<void>();
    final failed = expectLater(
      repository.push(
        repo.root,
        remote: 'origin',
        branch: 'main',
        head: head('main'),
        cancelled: cancel.future,
      ),
      throwsA(isA<GitCancelledException>()),
    );
    while (!repo.exists('started')) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    cancel.complete();
    await failed;
    expect(remote('main'), before);
  });
}
