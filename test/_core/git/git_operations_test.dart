import 'dart:async';
import 'dart:io';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../support/test_repository.dart';

void main() {
  late TestRepository repo;
  late GitOperations operations;

  setUp(() {
    repo = TestRepository.create();
    operations = GitOperations(environment: ShellEnvironment(Platform.environment));
  });

  tearDown(() async {
    await operations.dispose();
    repo.delete();
  });

  void hook(String name, String script) {
    repo
      ..write('.git/hooks/$name', '#!/bin/sh\n$script\n')
      ..executable('.git/hooks/$name', on: true);
  }

  Future<String> commit({Future<void>? cancelled}) => operations.run(repo.root, <String>[
    'commit',
    '--allow-empty',
    '-m',
    'x',
  ], cancelled: cancelled);

  Future<bool> alive(String pidFile) async {
    final pid = File(repo.path(pidFile)).readAsStringSync().trim();
    return (await Process.run('ps', <String>['-p', pid])).exitCode == 0;
  }

  Future<void> until(bool Function() done) async {
    while (!done()) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('returns the output and passes the input', () async {
    final hash = await operations.run(repo.root, const <String>[
      'hash-object',
      '--stdin',
    ], input: 'kept\n');
    expect(hash.trim(), repo.git(<String>['rev-parse', 'HEAD:kept.txt']).trim());
  });

  test('a failure has everything a hook said, from both outputs', () async {
    hook('pre-commit', 'echo "lint: 2 problems"; echo "fix them" >&2; exit 1');
    await expectLater(
      commit(),
      throwsA(
        isA<GitFailedException>().having(
          (e) => e.output,
          'output',
          allOf(contains('lint: 2 problems'), contains('fix them')),
        ),
      ),
    );
  });

  test('colors are removed', () async {
    hook('pre-commit', r'''printf '\033[31mred\033[0m\n' >&2; exit 1''');
    await expectLater(
      commit(),
      throwsA(isA<GitFailedException>().having((e) => e.output, 'output', 'red')),
    );
  });

  test('a password in a URL is not shown', () async {
    hook('pre-commit', 'echo "cannot reach https://me:s3cret@example.com/a.git" >&2; exit 1');
    await expectLater(
      commit(),
      throwsA(
        isA<GitFailedException>().having(
          (e) => '$e',
          'text',
          allOf(contains('https://example.com/a.git'), isNot(contains('s3cret'))),
        ),
      ),
    );
  });

  test('a cancelled command ends with everything it started', () async {
    hook('pre-commit', r'sleep 60 & echo $! > child.pid; wait');
    final cancel = Completer<void>();
    final running = commit(cancelled: cancel.future);
    final failed = expectLater(running, throwsA(isA<GitCancelledException>()));
    await until(() => repo.exists('child.pid') && repo.read('child.pid').trim().isNotEmpty);
    cancel.complete();
    await failed;
    expect(await alive('child.pid'), isFalse);
    expect(repo.exists('.git/index.lock'), isFalse);
  });

  test('dispose ends what runs', () async {
    hook('pre-commit', r'echo $$ > hook.pid; sleep 60');
    final failed = expectLater(commit(), throwsA(isA<GitCancelledException>()));
    await until(() => repo.exists('hook.pid') && repo.read('hook.pid').trim().isNotEmpty);
    await operations.dispose();
    await failed;
    expect(await alive('hook.pid'), isFalse);
  });

  test('something a hook leaves behind does not hold the answer', () async {
    hook('post-commit', r'sleep 5 & echo $! > left.pid');
    final watch = Stopwatch()..start();
    await commit();
    expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
    Process.killPid(int.parse(repo.read('left.pid').trim()));
  });

  test('never asks in a terminal', () async {
    hook('pre-commit', r'echo "$GIT_TERMINAL_PROMPT $GH_PROMPT_DISABLED" > asked.txt');
    await commit();
    expect(repo.read('asked.txt').trim(), '0 1');
  });

  test('runs another executable, found on PATH', () async {
    final folder = Directory.systemTemp.createTempSync('git_operations_bin');
    addTearDown(() => folder.deleteSync(recursive: true));
    File(p.join(folder.path, 'gh'))
      ..writeAsStringSync('#!/bin/sh\npwd; echo "\$1"\n')
      ..setLastModifiedSync(DateTime.now());
    Process.runSync('chmod', <String>['+x', p.join(folder.path, 'gh')]);
    final withGh = GitOperations(
      environment: ShellEnvironment(<String, String>{'PATH': '${folder.path}:/usr/bin:/bin'}),
    );
    addTearDown(withGh.dispose);
    expect(withGh.has('gh'), isTrue);
    expect(
      await withGh.run(repo.root, const <String>['a b'], executable: 'gh'),
      '${repo.root}\na b\n',
    );
  });

  for (final (text, clean) in const <(String, String)>[
    ('to https://me:pw@github.com/a', 'to https://github.com/a'),
    ('to https://me:p@ss@github.com/a', 'to https://github.com/a'),
    ('to https://me:p/ss@github.com/a', 'to https://github.com/a'),
    ('https://token@github.com/a and x@y.z', 'https://github.com/a and x@y.z'),
    ('http://localhost:8080/@scope/b', 'http://localhost:8080/@scope/b'),
    ('https://registry.npmjs.org/@scope/b', 'https://registry.npmjs.org/@scope/b'),
  ]) {
    test('without passwords: $text', () => expect(GitOperations.withoutPasswords(text), clean));
  }

  test('what a quick failure says is not lost while the app is busy', () async {
    hook('pre-commit', 'echo "lint failed" >&2; exit 1');
    for (var i = 0; i < 8; i++) {
      final failed = expectLater(
        commit(),
        throwsA(isA<GitFailedException>().having((e) => e.output, 'output', 'lint failed')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      sleep(const Duration(milliseconds: 60));
      await failed;
    }
  });
}
