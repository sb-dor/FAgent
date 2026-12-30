import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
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
import 'package:flutter_code_agent/project_copy_merge/data/project_copy_merge_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_repository.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late TestRepository project;
  late TestRepository copy;
  late AppDatabase database;
  late AgentHub hub;
  late GitOperations operations;
  late _Unsaved unsaved;
  late ProjectCopyMergeRepositoryImpl repository;
  late int projectId;
  late int copyId;

  setUp(() async {
    project = TestRepository.create()
      ..git(<String>['branch', '-M', 'main'])
      ..write('.gitignore', 'local/\n.env\n')
      ..commit();
    final folder = Directory.systemTemp.createTempSync('copy_merge').resolveSymbolicLinksSync();
    project.git(<String>['worktree', 'add', '-q', '-b', 'flarness/cart', '$folder/1']);
    copy = TestRepository.open('$folder/1');
    addTearDown(() => Directory(folder).deleteSync(recursive: true));
    final environment = ShellEnvironment(Platform.environment);
    database = AppDatabase(NativeDatabase.memory());
    hub = AgentHub(database: database, environment: environment);
    operations = GitOperations(environment: environment);
    unsaved = _Unsaved();
    repository = ProjectCopyMergeRepositoryImpl(
      database: database,
      hub: hub,
      git: GitCommand(environment: environment),
      operations: operations,
      unsavedFiles: unsaved,
    );
    projectId = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: project.root, name: 'app'));
    copyId = await database
        .into(database.projectsTable)
        .insert(
          ProjectsTableCompanion.insert(
            path: copy.root,
            name: 'app',
            parentId: Value<int?>(projectId),
            branch: const Value<String?>('flarness/cart'),
          ),
        );
  });

  tearDown(() async {
    await operations.dispose();
    await hub.dispose();
    await database.close();
    project.delete();
  });

  String head(TestRepository repository) => repository.git(<String>['rev-parse', 'HEAD']).trim();

  Future<void> merge() async => repository.merge(copyId, await repository.look(copyId));

  /// The project is as it was: the same commit, the same files, no merge half way.
  Future<void> expectUntouched(Future<void> Function() action, Matcher error) async {
    final (before, status) = (head(project), project.status());
    await expectLater(action(), throwsA(error));
    expect(head(project), before);
    expect(project.status(), status);
    expect(project.exists('.git/MERGE_HEAD'), isFalse);
  }

  test('nothing to merge', () async {
    final seen = await repository.look(copyId);
    expect(seen.branch, 'flarness/cart');
    expect(seen.into, 'main');
    expect(seen.count, 0);
    expect(seen.hasWork, isFalse);
  });

  test('tells the commits, then moves the branch of the project', () async {
    copy
      ..write('lib/cart.dart', 'cart')
      ..commit()
      ..write('lib/cart.dart', 'cart 2')
      ..commit();

    final seen = await repository.look(copyId);
    expect(seen.count, 2);
    expect(seen.subjects, <String>['commit', 'commit']);
    expect(seen.isReady, isTrue);
    await repository.merge(copyId, seen);

    expect(project.read('lib/cart.dart'), 'cart 2');
    expect(project.git(<String>['branch', '--show-current']), 'main\n');
    expect((await repository.look(copyId)).count, 0);
  });

  test('merges beside commits and uncommitted files of the project', () async {
    copy
      ..write('kept.txt', 'from the copy\n')
      ..commit();
    project
      ..write('new.txt', 'theirs\n')
      ..commit()
      ..write('dirty.txt', 'not committed\n')
      ..write('untracked.txt', 'mine\n');

    await merge();

    expect(project.read('kept.txt'), 'from the copy\n');
    expect(project.read('new.txt'), 'theirs\n');
    expect(project.status(), ' M dirty.txt\n?? untracked.txt\n');
    expect(project.git(<String>['log', '-1', '--format=%s']), "Merge branch 'flarness/cart'\n");
  });

  test('names the files in conflict and changes nothing', () async {
    copy
      ..write('kept.txt', 'from the copy\n')
      ..write('ok.txt', 'ok\n')
      ..commit();
    project
      ..write('kept.txt', 'from the project\n')
      ..commit();

    final seen = await repository.look(copyId);
    expect(seen.conflicts, <String>['kept.txt']);
    expect(seen.isReady, isFalse);
    await expectUntouched(() => repository.merge(copyId, seen), isA<BranchMovedException>());
  });

  test('names the uncommitted files of the project in the way', () async {
    copy
      ..write('kept.txt', 'from the copy\n')
      ..write('fresh.txt', 'from the copy\n')
      ..commit();
    project
      ..write('kept.txt', 'not committed\n')
      ..write('fresh.txt', 'mine\n')
      ..write('dirty.txt', 'not in the way\n');

    final seen = await repository.look(copyId);
    expect(seen.inTheWay, <String>['fresh.txt', 'kept.txt']);
    await expectUntouched(() => repository.merge(copyId, seen), isA<BranchMovedException>());
    expect(project.read('fresh.txt'), 'mine\n');
  });

  test('a file git ignores is not written over', () async {
    copy
      ..write('.env', 'from the copy\n')
      ..write('local/a.txt', 'from the copy\n')
      ..git(<String>['add', '-f', '.env', 'local/a.txt'])
      ..commit();
    project
      ..write('.env', 'mine\n')
      ..write('local/a.txt', 'mine\n')
      ..write('local/b.txt', 'mine\n');

    expect((await repository.look(copyId)).inTheWay, <String>['.env', 'local/a.txt']);
  });

  test('ignored files behind another name are in the way too', () async {
    project
      ..write('.git/info/exclude', 'ign\nIGN2\nign3.txt\n')
      ..write('ign/keys.txt', 'mine')
      ..write('IGN2', 'mine')
      ..write('ign3.txt', 'mine');
    copy
      ..write('ign', 'theirs')
      ..write('IGN2/x.txt', 'theirs')
      ..write('IGN3.txt', 'theirs')
      ..git(<String>['add', '-f', '-A', '.', 'ign', 'IGN2'])
      ..git(<String>['commit', '-qm', 'commit']);

    // Whether the last two names are one file is up to the disk.
    final isOne = File(project.path('IGN3.TXT')).existsSync();
    expect((await repository.look(copyId)).inTheWay, <String>[
      'IGN2',
      if (isOne) 'IGN3.txt',
      'ign',
    ]);
  });

  test('a file that becomes a folder, or changes its case, is not in the way', () async {
    copy
      ..remove('gone.txt')
      ..write('gone.txt/x.txt', 'x')
      ..git(<String>['mv', '-f', 'kept.txt', 'KEPT.txt'])
      ..commit();

    await merge();

    expect(project.read('gone.txt/x.txt'), 'x');
    expect(project.status(), isEmpty);
  });

  test('what is staged is in the way of a merge commit only', () async {
    copy
      ..write('kept.txt', 'from the copy\n')
      ..commit();
    project
      ..write('dirty.txt', 'staged\n')
      ..git(<String>['add', 'dirty.txt']);
    expect((await repository.look(copyId)).isReady, isTrue);

    project
      ..git(<String>['stash', '-q'])
      ..write('new.txt', 'theirs\n')
      ..commit()
      ..git(<String>['stash', 'pop', '-q', '--index']);
    expect((await repository.look(copyId)).inTheWay, <String>['dirty.txt']);
  });

  test('uncommitted files of the copy must be committed first', () async {
    copy
      ..write('kept.txt', 'from the copy\n')
      ..commit()
      ..write('later.txt', 'not committed\n');

    final seen = await repository.look(copyId);
    expect(seen.uncommitted, 1);
    expect(seen.isReady, isFalse);
  });

  test('a commit made since the question is not merged', () async {
    copy
      ..write('kept.txt', 'one\n')
      ..commit();
    final seen = await repository.look(copyId);
    copy
      ..write('kept.txt', 'two\n')
      ..commit();

    await expectUntouched(() => repository.merge(copyId, seen), isA<BranchMovedException>());
  });

  test('a hook that refuses leaves no merge half way', () async {
    copy
      ..write('kept.txt', 'from the copy\n')
      ..commit();
    project
      ..write('new.txt', 'theirs\n')
      ..commit()
      ..write('dirty.txt', 'not committed\n')
      ..write('.git/hooks/commit-msg', '#!/bin/sh\necho "no such ticket"\nexit 1\n')
      ..executable('.git/hooks/commit-msg', on: true);

    await expectUntouched(
      merge,
      isA<GitFailedException>().having((e) => e.output, 'output', contains('no such ticket')),
    );
    expect(project.read('dirty.txt'), 'not committed\n');
  });

  group('a hook that runs before the commit', () {
    void hook(String script) => project
      ..write('.git/hooks/pre-merge-commit', '#!/bin/sh\n$script\n')
      ..executable('.git/hooks/pre-merge-commit', on: true);

    setUp(() {
      copy
        ..write('kept.txt', 'from the copy')
        ..write('lib/cart.dart', 'cart')
        ..remove('gone.txt')
        ..commit();
      project
        ..write('new.txt', 'theirs')
        ..commit()
        ..write('dirty.txt', 'not committed');
    });

    void expectFiles() {
      expect(project.read('dirty.txt'), 'not committed');
      expect(project.read('kept.txt'), 'kept\n');
      expect(project.exists('gone.txt'), isTrue);
      expect(Directory(project.path('lib')).existsSync(), isFalse);
    }

    test('stages the files of the user and refuses: they stay', () async {
      hook('git add -u; exit 1');
      await expectUntouched(merge, isA<GitFailedException>());
      expectFiles();
    });

    test('is cancelled: nothing of the merge is left', () async {
      hook('touch "${project.path('.git/started')}"; sleep 20');
      final cancelled = Completer<void>();
      final seen = await repository.look(copyId);
      final (before, status) = (head(project), project.status());
      final merging = repository.merge(copyId, seen, cancelled: cancelled.future);
      final done = expectLater(merging, throwsA(isA<GitCancelledException>()));
      while (!project.exists('.git/started')) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      cancelled.complete();
      await done;

      expect(head(project), before);
      expect(project.status(), status);
      expectFiles();
      expect((await repository.look(copyId)).isReady, isTrue);
    });
  });

  test('the settings of the user do not keep it from merging', () async {
    copy
      ..write('kept.txt', 'from the copy')
      ..commit();
    project
      ..git(<String>['config', 'merge.ff', 'only'])
      ..write('new.txt', 'theirs')
      ..commit();

    await merge();

    expect(project.read('kept.txt'), 'from the copy');
  });

  test('refuses while an agent works in the project, or files are not saved', () async {
    copy
      ..write('kept.txt', 'from the copy\n')
      ..commit();
    unsaved.projects = <int>{projectId};
    await expectUntouched(merge, isA<UnsavedFilesException>());
    unsaved.projects = <int>{copyId};
    await expectUntouched(merge, isA<UnsavedFilesException>());
    unsaved.projects = <int>{};

    final chat = await database
        .into(database.sessionsTable)
        .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));
    final live = await hub.session(chat);
    live.status.value = SessionStatus.running;
    await expectUntouched(merge, isA<FilesInUseException>());
    live.status.value = SessionStatus.idle;
  });

  test('a project on a commit, not a branch, takes no merge', () async {
    copy
      ..write('kept.txt', 'from the copy\n')
      ..commit();
    project.git(<String>['checkout', '-q', '--detach']);

    final seen = await repository.look(copyId);
    expect(seen.into, isNull);
    expect(seen.isReady, isFalse);
  });
}

final class _Unsaved extends ChangeNotifier implements IUnsavedFiles {
  Set<int> projects = <int>{};

  @override
  int count({int? projectId}) => projects.contains(projectId) ? 1 : 0;

  @override
  Future<bool> saveAll({int? projectId}) async => true;

  @override
  void discard(int projectId) {}
}
