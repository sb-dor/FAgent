import 'dart:io';

import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/git_changes/data/git_changes_repository.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/turn_files/models/file_change_kind.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_repository.dart';

void main() {
  late TestRepository repo;
  late Directory bare;
  final repository = GitChangesRepositoryImpl(
    git: GitCommand(environment: ShellEnvironment(Platform.environment)),
  );

  setUp(() {
    repo = TestRepository.create()..git(<String>['branch', '-M', 'main']);
    bare = Directory.systemTemp.createTempSync('git_changes_remote');
    Process.runSync('git', <String>['init', '-q', '--bare', '-b', 'main', bare.path]);
  });

  tearDown(() {
    repo.delete();
    bare.deleteSync(recursive: true);
  });

  void addRemote([String name = 'origin']) => repo
    ..git(<String>['remote', 'add', name, bare.path])
    ..git(<String>['push', '-q', name, 'main'])
    ..git(<String>['remote', 'set-head', name, 'main']);

  Future<GitChanges> read([String? folder]) async =>
      (await repository.changes(folder ?? repo.root))!;

  test('outside git there is nothing', () async {
    final folder = Directory.systemTemp.createTempSync('no_git');
    addTearDown(() => folder.deleteSync(recursive: true));
    expect(await repository.changes(folder.path), isNull);
    expect(await repository.changes('${folder.path}/gone'), isNull);
  });

  test('lists every changed file, a rename with its old name', () async {
    repo
      ..write('dirty.txt', 'v2\n')
      ..write('lib/[id].dart', '')
      ..write('Новый файл.txt', '')
      ..write('line\nend.txt', '')
      ..remove('gone.txt')
      ..git(<String>['mv', 'old_name.txt', 'new_name.txt']);
    final files = (await read()).files;
    expect(
      <(String, FileChangeKind)>[for (final file in files) (file.path, file.kind)],
      <(String, FileChangeKind)>[
        ('dirty.txt', FileChangeKind.modified),
        ('gone.txt', FileChangeKind.deleted),
        ('lib/[id].dart', FileChangeKind.added),
        ('line\nend.txt', FileChangeKind.added),
        ('new_name.txt', FileChangeKind.renamed),
        ('Новый файл.txt', FileChangeKind.added),
      ],
    );
    expect(files[4].from, 'old_name.txt');
  });

  test('a file taken out of the index only is one row', () async {
    repo.git(<String>['rm', '-q', '--cached', 'kept.txt']);
    expect((await read()).files.single.kind, FileChangeKind.modified);
  });

  test('a repository inside is left out', () async {
    TestRepository.init(repo.path('nested'));
    expect((await read()).files, isEmpty);
  });

  test('a file with a conflict is told', () async {
    repo
      ..git(<String>['switch', '-qc', 'other'])
      ..write('dirty.txt', 'theirs\n')
      ..commit()
      ..git(<String>['switch', '-q', 'main'])
      ..write('dirty.txt', 'ours\n')
      ..commit();
    Process.runSync('git', <String>['-C', repo.root, 'merge', 'other']);
    expect((await read()).files.single.isConflict, isTrue);
  });

  test('a folder of the repository, or a link to it, gives the root', () async {
    repo.write('packages/a/x.txt', '');
    final link = Link('${bare.path}/link')..createSync(repo.root);
    expect((await read(repo.path('packages/a'))).root, repo.root);
    expect((await read(link.path)).root, repo.root);
  });

  test('without a remote there is nothing to push', () async {
    final changes = await read();
    expect(changes.branch, 'main');
    expect(changes.remote, isNull);
    expect(changes.canPush, isFalse);
    expect(changes.canPropose, isFalse);
  });

  test('without a commit', () async {
    final folder = Directory.systemTemp.createTempSync('unborn');
    addTearDown(() => folder.deleteSync(recursive: true));
    Process.runSync('git', <String>['init', '-q', '-b', 'main', folder.path]);
    Process.runSync('git', <String>['-C', folder.path, 'remote', 'add', 'origin', bare.path]);
    File('${folder.path}/a.txt').writeAsStringSync('');
    final changes = await read(folder.path);
    expect(changes.branch, 'main');
    expect(changes.files.single.path, 'a.txt');
    expect(changes.canPush, isFalse);
  });

  test('commits on main', () async {
    addRemote();
    expect((await read()).canPush, isFalse);
    repo
      ..write('a.txt', '')
      ..commit()
      ..write('b.txt', '')
      ..git(<String>['add', '-A'])
      ..git(<String>['commit', '-qm', 'second\n\nbody']);
    final changes = await read();
    expect(changes.canPush, isTrue);
    expect(changes.unpushed, <String>['second', 'commit']);
    expect(changes.unpushedCount, 2);
    expect(changes.proposedCount, 2);
    expect(changes.isOnMain, isTrue);
    expect(changes.isPublished, isTrue);
  });

  test('a branch the remote does not have yet', () async {
    addRemote();
    repo
      ..git(<String>['switch', '-qc', 'feature/a', '--track', 'origin/main'])
      ..write('a.txt', '')
      ..commit();
    final changes = await read();
    expect(changes.branch, 'feature/a');
    expect(changes.mainBranch, 'main');
    expect(changes.isOnMain, isFalse);
    expect(changes.isPublished, isFalse);
    expect(changes.unpushedCount, 1);
    expect(changes.canPush, isTrue);
  });

  test('a pushed branch still has something to propose', () async {
    addRemote();
    repo
      ..git(<String>['switch', '-qc', 'feature'])
      ..write('a.txt', '')
      ..commit()
      ..git(<String>['push', '-q', 'origin', 'feature']);
    final changes = await read();
    expect(changes.canPush, isFalse);
    expect(changes.proposedCount, 1);
  });

  test('a checked out commit has no branch', () async {
    addRemote();
    repo.git(<String>['checkout', '-q', '--detach']);
    final changes = await read();
    expect(changes.branch, isNull);
    expect(changes.isOnMain, isTrue);
    expect(changes.canPush, isFalse);
  });

  test('the remote git would push to', () async {
    addRemote();
    repo
      ..git(<String>['remote', 'add', 'fork', 'git@github.com:me/app.git'])
      ..git(<String>['remote', 'add', 'upstream', 'https://github.com/them/app.git']);
    expect((await read()).remote!.name, 'origin');
    repo.git(<String>['config', 'remote.pushDefault', 'fork']);
    final changes = await read();
    expect(changes.remote!.address, 'github.com/me/app');
    expect(changes.target!.address, 'github.com/them/app');
    repo.git(<String>['config', 'branch.main.pushRemote', 'origin']);
    expect((await read()).remote!.name, 'origin');
  });

  test('reading changes nothing in the repository', () async {
    addRemote();
    repo.write('dirty.txt', 'v1\n');
    final before = repo.gitFolderHashes();
    await read();
    expect(repo.gitFolderHashes(), before);
  });

  test('a remote without a name is not replaced by another one', () async {
    addRemote();
    repo
      ..git(<String>['switch', '-qc', 'fork'])
      ..git(<String>['config', 'branch.fork.pushRemote', 'https://github.com/fork/b.git']);
    expect((await read()).remote, isNull);
  });

  test('a branch that follows a local one goes to origin', () async {
    addRemote();
    repo.git(<String>['switch', '-qc', 'mine', '--track', 'main']);
    expect((await read()).remote?.name, 'origin');
  });

  test('a status git cannot read is told in its words', () async {
    repo.write('.git/index', 'broken');
    await expectLater(
      repository.changes(repo.root),
      throwsA(isA<GitFailedException>().having((e) => e.output, 'output', contains('index'))),
    );
  });
}
