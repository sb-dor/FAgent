import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files_exception.dart';
import 'package:flutter_code_agent/commit_creation/data/commit_repository.dart';
import 'package:flutter_code_agent/git_changes/data/git_changes_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_repository.dart';

void main() {
  late TestRepository repo;
  late AppDatabase database;
  late AgentHub hub;
  late GitOperations operations;
  late _Unsaved unsaved;
  late CommitRepositoryImpl repository;
  final environment = ShellEnvironment(Platform.environment);

  setUp(() {
    repo = TestRepository.create();
    database = AppDatabase(NativeDatabase.memory());
    hub = AgentHub(database: database, environment: environment);
    operations = GitOperations(environment: environment);
    unsaved = _Unsaved();
    repository = CommitRepositoryImpl(operations: operations, hub: hub, unsavedFiles: unsaved);
  });

  tearDown(() async {
    await operations.dispose();
    await hub.dispose();
    await database.close();
    repo.delete();
  });

  /// Commits [paths] as the list of changes has them now.
  Future<String> commit(
    Set<String> paths, {
    String message = 'message',
    Future<void>? cancelled,
  }) async {
    final changes = await GitChangesRepositoryImpl(git: GitCommand(environment: environment))
        .changes(repo.root);
    final files = changes!.files.where((file) => paths.contains(file.path)).toList();
    expect(files, hasLength(paths.length));
    return repository.commit(
      repo.root,
      projectId: 1,
      files: files,
      message: message,
      cancelled: cancelled,
    );
  }

  /// `M\tpath` of every file in the last commit.
  Set<String> committed() => repo
      .git(<String>[
        '-c',
        'core.quotePath=false',
        'show',
        '--format=',
        '--name-status',
        '-M',
        'HEAD',
      ])
      .trim()
      .split('\n')
      .toSet();

  void hook(String name, String script) => repo
    ..write('.git/hooks/$name', '#!/bin/sh\n$script\n')
    ..executable('.git/hooks/$name', on: true);

  test('commits the chosen files only, and tells the hash', () async {
    repo
      ..write('dirty.txt', 'v2\n')
      ..write('kept.txt', 'mine\n')
      ..write('lib/new.dart', 'new')
      ..remove('gone.txt');
    final hash = await commit(<String>{'dirty.txt', 'lib/new.dart', 'gone.txt'});
    expect(committed(), <String>{'M\tdirty.txt', 'A\tlib/new.dart', 'D\tgone.txt'});
    expect(repo.status(), ' M kept.txt\n');
    expect(repo.git(<String>['rev-parse', 'HEAD']), startsWith(hash));
    expect(hash.length, greaterThan(3));
  });

  test('what the user staged for another file stays staged', () async {
    repo
      ..write('kept.txt', 'staged\n')
      ..git(<String>['add', 'kept.txt'])
      ..write('kept.txt', 'later\n')
      ..write('dirty.txt', 'v2\n');
    await commit(<String>{'dirty.txt'});
    expect(committed(), <String>{'M\tdirty.txt'});
    expect(repo.git(<String>['show', ':kept.txt']), 'staged\n');
    expect(repo.read('kept.txt'), 'later\n');
  });

  test('a staged rename takes the old name along', () async {
    repo.git(<String>['mv', 'old_name.txt', 'new_name.txt']);
    await commit(<String>{'new_name.txt'});
    expect(committed(), <String>{'R100\told_name.txt\tnew_name.txt'});
    expect(repo.status(), isEmpty);
  });

  test('names that look like patterns or options are names', () async {
    final names = <String>{
      '[id].dart',
      '-m.txt',
      ':top.txt',
      'с пробелом.txt',
      '*.txt',
      'a\nb.txt',
    };
    for (final name in names) {
      repo.write(name, name);
    }
    repo.write('i.dart', 'not chosen');
    await commit(names);
    expect(repo.status(), '?? i.dart\n');
  });

  test('the message is taken as it is', () async {
    repo.write('dirty.txt', 'v2\n');
    await commit(<String>{'dirty.txt'}, message: 'fix: "a" \$HOME\n\n# not a comment\n- тест');
    expect(
      repo.git(<String>['log', '-1', '--format=%B']).trim(),
      'fix: "a" \$HOME\n\n# not a comment\n- тест',
    );
  });

  test('a failed hook is told in its own words, and the index is as it was', () async {
    hook('pre-commit', 'echo "lint failed" >&2; exit 1');
    repo
      ..write('dirty.txt', 'v2\n')
      ..write('kept.txt', 'staged\n')
      ..git(<String>['add', 'kept.txt'])
      ..write('lib/new.dart', 'new');
    final before = repo.status();
    await expectLater(
      commit(<String>{'dirty.txt', 'lib/new.dart'}),
      throwsA(isA<GitFailedException>().having((e) => e.output, 'output', 'lint failed')),
    );
    expect(repo.status(), before);
  });

  test('what a hook formats goes into the commit', () async {
    hook('pre-commit', 'echo formatted > dirty.txt; git add dirty.txt');
    repo.write('dirty.txt', 'v2\n');
    await commit(<String>{'dirty.txt'});
    expect(repo.git(<String>['show', 'HEAD:dirty.txt']), 'formatted\n');
    expect(repo.status(), isEmpty);
  });

  test('what a hook generates goes into the commit', () async {
    hook('pre-commit', 'echo generated > gen.txt; git add gen.txt');
    repo.write('dirty.txt', 'v2\n');
    await commit(<String>{'dirty.txt'});
    expect(committed(), <String>{'M\tdirty.txt', 'A\tgen.txt'});
    expect(repo.status(), isEmpty);
  });

  test('a hook that never ends can be stopped', () async {
    hook('pre-commit', 'touch started; sleep 60');
    repo
      ..write('dirty.txt', 'v2\n')
      ..write('new.txt', '');
    final cancel = Completer<void>();
    final failed = expectLater(
      commit(<String>{'dirty.txt', 'new.txt'}, cancelled: cancel.future),
      throwsA(isA<GitCancelledException>()),
    );
    while (!repo.exists('started')) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    cancel.complete();
    await failed;
    repo.remove('started');
    expect(repo.status(), ' M dirty.txt\n?? new.txt\n');
    hook('pre-commit', 'exit 0');
    await commit(<String>{'dirty.txt', 'new.txt'});
    expect(repo.status(), isEmpty);
  });

  test('the first commit of a repository', () async {
    Directory(repo.path('.git')).deleteSync(recursive: true);
    repo
      ..git(<String>['init', '-q'])
      ..git(<String>['config', 'user.email', 'test@example.com'])
      ..git(<String>['config', 'user.name', 'Test']);
    hook('pre-commit', 'exit 1');
    await expectLater(commit(<String>{'kept.txt'}), throwsA(isA<GitFailedException>()));
    expect(repo.status(), contains('?? kept.txt'));
    hook('pre-commit', 'exit 0');
    await commit(<String>{'kept.txt'});
    expect(committed(), <String>{'A\tkept.txt'});
  });

  test('during a merge git refuses, and says so', () async {
    repo
      ..git(<String>['switch', '-qc', 'other'])
      ..write('dirty.txt', 'theirs\n')
      ..commit()
      ..git(<String>['switch', '-q', '-'])
      ..write('dirty.txt', 'ours\n')
      ..commit();
    Process.runSync('git', <String>['-C', repo.root, 'merge', 'other']);
    repo.write('kept.txt', 'v2\n');
    await expectLater(
      commit(<String>{'kept.txt'}),
      throwsA(isA<GitFailedException>().having((e) => e.output, 'output', contains('merge'))),
    );
  });

  test('not while an agent works there, and not with unsaved files', () async {
    repo.write('dirty.txt', 'v2\n');
    final project = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(name: 'app', path: repo.root));
    final chat = await hub.session(
      await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: project, agentId: 'claude')),
    );
    chat.status.value = SessionStatus.running;
    await expectLater(commit(<String>{'dirty.txt'}), throwsA(isA<FilesInUseException>()));
    chat.status.value = SessionStatus.idle;
    unsaved.unsaved = 1;
    await expectLater(commit(<String>{'dirty.txt'}), throwsA(isA<UnsavedFilesException>()));
    expect(repo.status(), ' M dirty.txt\n');
  });
}

final class _Unsaved extends ChangeNotifier implements IUnsavedFiles {
  int unsaved = 0;

  @override
  int count({int? projectId}) => unsaved;

  @override
  Future<bool> saveAll({int? projectId}) async => true;

  @override
  void discard(int projectId) {}
}
