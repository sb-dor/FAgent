import 'dart:io';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:flutter_code_agent/pull_request_status/data/pull_request_status_repository.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';
import 'package:flutter_test/flutter_test.dart';

/// Against a `gh` that is a script.
void main() {
  late Directory folder;
  late GitOperations operations;
  late PullRequestStatusRepositoryImpl repository;

  void gh(String script) {
    File('${folder.path}/bin/gh')
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\necho "\$@" >> "${folder.path}/asked"\n$script\n');
    Process.runSync('chmod', <String>['+x', '${folder.path}/bin/gh']);
  }

  String asked() {
    final file = File('${folder.path}/asked');
    return file.existsSync() ? file.readAsStringSync().trim() : '';
  }

  setUp(() {
    folder = Directory.systemTemp.createTempSync('pull_request_status');
    operations = GitOperations(
      environment: ShellEnvironment(<String, String>{
        ...Platform.environment,
        'PATH': '${folder.path}/bin:/usr/bin:/bin',
      }),
    );
    repository = PullRequestStatusRepositoryImpl(operations: operations);
    gh(
      r'''echo '{"number":12,"title":"Cart","url":"https://github.com/a/b/pull/12","state":"OPEN","headRefName":"feature","statusCheckRollup":[]}' ''',
    );
  });
  tearDown(() async {
    await operations.dispose();
    folder.deleteSync(recursive: true);
  });

  const origin = GitRemote(name: 'origin', host: 'github.com', path: 'a/b');

  GitChanges changes({
    String? branch = 'feature',
    GitRemote remote = origin,
    GitRemote target = origin,
    bool isPublished = true,
  }) => GitChanges(
    root: folder.path,
    files: const <GitFile>[],
    head: 'abc',
    branch: branch,
    mainBranch: 'main',
    remote: remote,
    target: target,
    isPublished: isPublished,
  );

  test('asks for the request of the branch', () async {
    final status = await repository.find(changes());
    expect(status?.number, 12);
    expect(asked(), startsWith('pr view feature --repo=github.com/a/b --json=number,title,url,'));
  });

  test('a fork is named by its owner', () async {
    await repository.find(
      changes(
        remote: const GitRemote(name: 'origin', host: 'github.com', path: 'me/b'),
        target: const GitRemote(name: 'upstream', host: 'github.com', path: 'a/b'),
      ),
    );
    expect(asked(), startsWith('pr view me:feature --repo=github.com/a/b '));
  });

  test('is not asked where there can be none', () async {
    const gitLab = GitRemote(name: 'origin', host: 'gitlab.com', path: 'a/b');
    expect(await repository.find(changes(branch: null)), isNull);
    expect(await repository.find(changes(branch: 'main')), isNull);
    expect(await repository.find(changes(isPublished: false)), isNull);
    expect(await repository.find(changes(remote: gitLab, target: gitLab)), isNull);
    expect(asked(), isEmpty);
  });

  test('no request is no error', () async {
    gh('echo "no pull requests found for branch \\"feature\\"" >&2; exit 1');
    expect(await repository.find(changes()), isNull);
  });

  test('a branch named like a number is not a request of another branch', () async {
    expect(await repository.find(changes(branch: '12')), isNull);
  });

  test('without gh there is nothing, a gh that is not signed in counts as none', () async {
    gh('echo "To get started with GitHub CLI, please run:  gh auth login" >&2; exit 4');
    expect(await repository.find(changes()), isNull);
    File('${folder.path}/bin/gh').deleteSync();
    expect(await repository.find(changes()), isNull);
  });

  test('anything else is told', () async {
    gh('echo "error connecting to api.github.com" >&2; exit 1');
    await expectLater(repository.find(changes()), throwsA(isA<GitFailedException>()));
    gh('echo "<html>"');
    await expectLater(repository.find(changes()), throwsFormatException);
  });

  test('the log of a job is made readable; one that cannot be read is none', () async {
    const check = PullRequestCheck(name: 'test', state: CheckState.failed, jobId: '7');
    gh(r'printf "test\tRun\t2026-12-30T10:00:00.1Z Expected: 1\n"');
    expect(await repository.failedLog(changes(), check), 'Expected: 1');
    expect(asked(), 'run view --repo=github.com/a/b --job=7 --log-failed');
    gh('echo "log not found" >&2; exit 1');
    expect(await repository.failedLog(changes(), check), isNull);
    expect(
      await repository.failedLog(
        changes(),
        const PullRequestCheck(name: 'other', state: CheckState.failed),
      ),
      isNull,
    );
  });
}
