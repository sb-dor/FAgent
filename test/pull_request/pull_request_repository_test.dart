import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/branch_push/data/branch_push_repository.dart';
import 'package:flutter_code_agent/git_changes/data/git_changes_repository.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/pull_request/data/pull_request_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_repository.dart';

/// Against a `gh` that only writes down what it is asked, and a GitHub that is a folder.
void main() {
  late TestRepository repo;
  late Directory folder;
  late String bare;
  late AppDatabase database;
  late AgentHub hub;
  late GitOperations operations;
  late PullRequestRepositoryImpl repository;
  late ShellEnvironment environment;

  void gh(String script) {
    final file = File('${folder.path}/bin/gh')
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\n$script\n');
    Process.runSync('chmod', <String>['+x', file.path]);
  }

  setUp(() {
    folder = Directory.systemTemp.createTempSync('pull_request');
    bare = '${folder.path}/bare';
    Process.runSync('git', <String>['init', '-q', '--bare', '-b', 'main', bare]);
    repo = TestRepository.create()
      ..git(<String>['branch', '-M', 'main'])
      ..git(<String>['remote', 'add', 'origin', 'https://github.com/a/b.git']);
    environment = ShellEnvironment(<String, String>{
      ...Platform.environment,
      'PATH': '${folder.path}/bin:/usr/bin:/bin',
    });
    database = AppDatabase(NativeDatabase.memory());
    hub = AgentHub(database: database, environment: environment);
    operations = GitOperations(environment: environment);
    repository = PullRequestRepositoryImpl(
      operations: operations,
      push: _FolderPush(operations, bare),
      hub: hub,
    );
    repo
      ..git(<String>['push', '-q', bare, 'main'])
      ..git(<String>['fetch', '-q', bare, 'main:refs/remotes/origin/main']);
    gh('exit 1');
  });

  tearDown(() async {
    await operations.dispose();
    await hub.dispose();
    await database.close();
    repo.delete();
    folder.deleteSync(recursive: true);
  });

  void commit(String name, String message) => repo
    ..write(name, name)
    ..git(<String>['add', '-A'])
    ..git(<String>['commit', '-qm', message]);

  Future<GitChanges> changes() async =>
      (await GitChangesRepositoryImpl(git: GitCommand(environment: environment))
          .changes(repo.root))!;

  Future<Uri> open({bool withCli = true, String? newBranch, String title = 'A "title"'}) async =>
      repository.open(
        await changes(),
        base: 'main',
        title: title,
        body: 'line 1\n`line` 2',
        withCli: withCli,
        newBranch: newBranch,
      );

  String? remote(String branch) {
    final result = Process.runSync('git', <String>[
      '-C',
      bare,
      'rev-parse',
      '-q',
      '--verify',
      branch,
    ]);
    return result.exitCode == 0 ? '${result.stdout}'.trim() : null;
  }

  test('one commit gives its own words', () async {
    commit('a.txt', 'feat: a\n\nBecause.\n\nCo-Authored-By: X <x@example.com>');
    final draft = await repository.prepare(await changes());
    expect(draft.title, 'feat: a');
    expect(draft.body, 'Because.');
    expect(draft.hasCli, isFalse);
  });

  test('several commits give a list', () async {
    commit('a.txt', 'first\n\nbody');
    commit('b.txt', 'second');
    final draft = await repository.prepare(await changes());
    expect(draft.title, 'first');
    expect(draft.body, '- first\n- second');
    expect(draft.subjects, <String>['second', 'first']);
  });

  test('gh counts only when it is signed in for the host', () async {
    commit('a.txt', 'a');
    gh(r'[ "$1 $2 $3 $4" = "auth status --hostname github.com" ]');
    expect((await repository.prepare(await changes())).hasCli, isTrue);
    File('${folder.path}/bin/gh').deleteSync();
    expect((await repository.prepare(await changes())).hasCli, isFalse);
  });

  test('creates it with gh', () async {
    gh(
      'printf "%s\\n" "\$@" > ${folder.path}/asked.txt; cat > ${folder.path}/body.txt; '
      'echo https://github.com/a/b/pull/7',
    );
    repo.git(<String>['switch', '-qc', 'feature']);
    commit('a.txt', 'a');
    expect(await open(), Uri.parse('https://github.com/a/b/pull/7'));
    expect(File('${folder.path}/asked.txt').readAsLinesSync(), <String>[
      'pr',
      'create',
      '--repo=github.com/a/b',
      '--head=feature',
      '--base=main',
      '--title=A "title"',
      '--body-file=-',
    ]);
    expect(File('${folder.path}/body.txt').readAsStringSync(), 'line 1\n`line` 2');
    expect(remote('feature'), repo.git(<String>['rev-parse', 'HEAD']).trim());
  });

  test('on main the commits get a branch of their own first', () async {
    commit('a.txt', 'a');
    repo.write('dirty.txt', 'mine\n');
    final main = remote('main');
    final uri = await open(withCli: false, newBranch: 'my-work');
    expect(uri.path, '/a/b/compare/main...my-work');
    expect(repo.git(<String>['branch', '--show-current']).trim(), 'my-work');
    expect(remote('main'), main);
    expect(remote('my-work'), isNotNull);
    expect(repo.read('dirty.txt'), 'mine\n');
  });

  test('a try that failed half way can be repeated', () async {
    commit('a.txt', 'a');
    gh('echo "HTTP 502" >&2; exit 1');
    final before = await changes();
    Future<Uri> attempt() => repository.open(
      before,
      base: 'main',
      title: 't',
      body: '',
      withCli: true,
      newBranch: 'my-work',
    );
    await expectLater(
      attempt(),
      throwsA(isA<GitFailedException>().having((e) => e.output, 'output', 'HTTP 502')),
    );
    gh('echo https://github.com/a/b/pull/8');
    expect(await attempt(), Uri.parse('https://github.com/a/b/pull/8'));
  });

  test('a pull request that is there already is the answer', () async {
    gh(
      r'echo "a pull request for branch \"feature\" into branch \"main\" already exists:" >&2; '
      'echo "https://github.com/a/b/pull/3" >&2; exit 1',
    );
    repo.git(<String>['switch', '-qc', 'feature']);
    commit('a.txt', 'a');
    expect(await open(), Uri.parse('https://github.com/a/b/pull/3'));
  });

  test('the main branch is no new branch', () async {
    commit('a.txt', 'a');
    final main = remote('main');
    await expectLater(
      open(withCli: false, newBranch: 'main'),
      throwsA(isA<GitFailedException>().having((e) => e.output, 'output', contains('exists'))),
    );
    expect(remote('main'), main);
  });

  test('commits the user has not seen get no branch', () async {
    commit('a.txt', 'a');
    final shown = await changes();
    commit('b.txt', 'b');
    await expectLater(
      repository.open(shown, base: 'main', title: 't', body: '', withCli: false, newBranch: 'x'),
      throwsA(isA<BranchMovedException>()),
    );
    expect(repo.git(<String>['branch', '--show-current']).trim(), 'main');
  });

  test('a history that cannot be read is told in the words of git', () async {
    commit('a.txt', 'a');
    final shown = await changes();
    repo.git(<String>['update-ref', '-d', 'refs/remotes/origin/main']);
    await expectLater(repository.prepare(shown), throwsA(isA<GitFailedException>()));
  });

  for (final name in const <String>['taken', 'bad name', '-x', 'a..b', '']) {
    test('git refuses the name "$name"', () async {
      repo.git(<String>['branch', 'taken']);
      commit('a.txt', 'a');
      await expectLater(open(newBranch: name), throwsA(isA<GitFailedException>()));
      expect(repo.git(<String>['branch', '--show-current']).trim(), 'main');
    });
  }
}

/// Pushes to the folder instead of the remote.
final class _FolderPush implements IBranchPushRepository {
  const _FolderPush(this._operations, this._folder);

  final GitOperations _operations;
  final String _folder;

  @override
  Future<void> push(
    String root, {
    required String remote,
    required String branch,
    required String head,
    Future<void>? cancelled,
  }) => _operations.run(root, <String>['push', '-q', _folder, 'refs/heads/$branch']);
}
