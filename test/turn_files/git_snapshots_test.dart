import 'dart:async';
import 'dart:io';

import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/turn_files/data/git_command.dart';
import 'package:flutter_code_agent/turn_files/data/git_snapshots.dart';
import 'package:flutter_code_agent/turn_files/models/snapshot_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/test_repository.dart';

void main() {
  const chat = 7;
  late ShellEnvironment environment;
  late TestRepository repo;
  late Directory store;
  late GitSnapshots snapshots;

  setUpAll(() async => environment = await ShellEnvironment.resolve());

  setUp(() {
    repo = TestRepository.create();
    // A quote, a colon and a space: the characters of a list of object folders.
    store = Directory(p.join(Directory.systemTemp.createTempSync('snapshots').path, 'a "b": c'));
    snapshots = GitSnapshots(
      git: GitCommand(environment: environment),
      folder: store.path,
    );
  });

  tearDown(() {
    repo.delete();
    store.parent.deleteSync(recursive: true);
  });

  Future<String> take() => snapshots.take(chat, repo.root);

  /// Those of [paths] that are files in [tree].
  Future<Map<String, SnapshotFile>> filesIn(String tree, Set<String> paths) async {
    // The tree without files, which every git knows.
    const empty = '4b825dc642cb6eb9a060e54bf8d69288fbee4904';
    final changes = await snapshots.changes(chat, repo.root, empty, tree);
    return <String, SnapshotFile>{for (final path in paths) path: ?changes[path]?.after};
  }

  /// The state of [paths] on disk, as [GitSnapshots.write] expects it.
  Future<Map<String, SnapshotFile?>> now(Iterable<String> paths) async {
    final files = await snapshots.current(chat, repo.root, paths.toSet());
    return <String, SnapshotFile?>{for (final path in paths) path: files[path]};
  }

  /// Takes everything between [before] and the disk back.
  Future<Map<String, String>> takeBack(String before) async {
    final changes = await snapshots.changes(chat, repo.root, before, await take());
    return snapshots.write(
      chat,
      repo.root,
      target: <String, SnapshotFile?>{
        for (final MapEntry(:key, :value) in changes.entries) key: value.before,
      },
      now: <String, SnapshotFile?>{
        for (final MapEntry(:key, :value) in changes.entries) key: value.after,
      },
    );
  }

  test('a snapshot leaves the index and the objects of the repository alone', () async {
    repo
      ..write('staged.txt', 'staged\n')
      ..git(<String>['add', 'staged.txt'])
      ..write('new file.txt', 'new\n');
    final before = repo.gitFolderHashes();
    final status = repo.status();

    await take();

    expect(repo.gitFolderHashes(), before);
    expect(repo.status(), status);
  });

  test('changes lists new, edited, deleted and moved files with both states', () async {
    repo
      ..write('dirty.txt', 'mine\n')
      ..write('.gitignore', 'ignored\n')
      ..write('ignored', '1');
    final before = await take();
    repo
      ..write('dirty.txt', 'agent\n')
      ..write('lib/two\nlines.dart', 'x')
      ..write('ignored', '2')
      ..remove('gone.txt')
      ..git(<String>['mv', 'old_name.txt', 'new_name.txt']);

    final changes = await snapshots.changes(chat, repo.root, before, await take());

    expect(changes.keys.toSet(), <String>{
      'dirty.txt',
      'gone.txt',
      'lib/two\nlines.dart',
      'new_name.txt',
      'old_name.txt',
    });
    expect(changes['gone.txt']!.after, isNull);
    expect(changes['lib/two\nlines.dart']!.before, isNull);
    expect(changes['dirty.txt']!.before, isNot(changes['dirty.txt']!.after));
    expect(changes['new_name.txt']!.after, changes['old_name.txt']!.before);
  });

  test('files a turn committed itself are changes too', () async {
    final before = await take();
    repo
      ..write('lib/a.dart', 'a')
      ..commit();
    expect((await snapshots.changes(chat, repo.root, before, await take())).keys, <String>[
      'lib/a.dart',
    ]);
  });

  test('everything a turn did comes back: the same tree and the same status', () async {
    repo
      ..write('run.sh', '#!/bin/sh\n')
      ..executable('run.sh', on: true)
      ..write('folder/x.txt', 'x')
      ..write('was_file', 'file')
      ..link('link', 'kept.txt')
      ..commit()
      ..write('dirty.txt', 'mine\n')
      ..write('untracked.txt', 'mine too\n');
    final status = repo.status();
    final before = await take();
    repo
      ..write('dirty.txt', 'agent\n')
      ..remove('untracked.txt')
      ..executable('run.sh', on: false)
      ..removeFolder('folder')
      ..write('folder', 'a file now')
      ..remove('was_file')
      ..write('was_file/inside.txt', 'a folder now')
      ..remove('link')
      ..write('link', 'a file now')
      ..write('new/deep/file.dart', 'new');

    expect(await takeBack(before), isEmpty);

    expect(repo.read('dirty.txt'), 'mine\n');
    expect(repo.read('untracked.txt'), 'mine too\n');
    expect(repo.read('folder/x.txt'), 'x');
    expect(repo.read('was_file'), 'file');
    expect(Link(repo.path('link')).targetSync(), 'kept.txt');
    expect(File(repo.path('run.sh')).statSync().mode & 0x40, isNot(0));
    expect(Directory(repo.path('new')).existsSync(), isFalse);
    expect(repo.status(), status);
    expect(await take(), before);
  });

  test('content goes through the filters of the repository', () async {
    repo
      ..write('.gitattributes', '*.txt text eol=crlf\n')
      ..write('a.txt', 'one\r\ntwo\r\n')
      ..commit();
    final before = await take();
    repo.write('a.txt', 'agent\r\n');
    expect(await takeBack(before), isEmpty);
    expect(repo.read('a.txt'), 'one\r\ntwo\r\n');
  });

  test('a folder with files git does not know is not removed for a file', () async {
    repo
      ..write('.gitignore', '*.log\n')
      ..write('a', 'file')
      ..commit();
    final before = await take();
    repo
      ..remove('a')
      ..write('a/b.txt', 'b')
      ..write('a/keep.log', 'mine');

    final failed = await takeBack(before);

    expect(failed.keys, <String>['a']);
    expect(repo.read('a/keep.log'), 'mine');
  });

  test('nothing is written through a link that took the place of a folder', () async {
    final outside = Directory.systemTemp.createTempSync('outside');
    addTearDown(() => outside.deleteSync(recursive: true));
    repo
      ..write('folder/x.txt', 'x')
      ..commit();
    final before = await take();
    repo.removeFolder('folder');
    final current = await now(<String>['folder/x.txt']);
    repo.link('folder', outside.path);

    final target = await filesIn(before, <String>{'folder/x.txt'});
    final failed = await snapshots.write(chat, repo.root, target: target, now: current);

    expect(failed.keys, <String>['folder/x.txt']);
    expect(outside.listSync(), isEmpty);
  });

  test('a file that is there although the snapshot did not see it stays', () async {
    repo
      ..write('a.log', 'agent')
      ..commit();
    final target = await filesIn(await take(), <String>{'a.log'});
    repo
      ..git(<String>['rm', '-q', '--cached', 'a.log'])
      ..write('.gitignore', '*.log\n')
      ..write('a.log', 'mine');

    final failed = await snapshots.write(
      chat,
      repo.root,
      target: target,
      now: const <String, SnapshotFile?>{'a.log': null},
    );

    expect(failed.keys, <String>['a.log']);
    expect(repo.read('a.log'), 'mine');
  });

  test('an embedded repository is not a file of the snapshot', () async {
    final before = await take();
    TestRepository.init(p.join(repo.root, 'embedded'));
    final after = await take();
    expect(await snapshots.changes(chat, repo.root, before, after), isEmpty);
    expect(await filesIn(after, <String>{'embedded'}), isEmpty);
  });

  test('a repository without a commit has snapshots', () async {
    final empty = Directory.systemTemp.createTempSync('empty_repo');
    addTearDown(() => empty.deleteSync(recursive: true));
    Process.runSync('git', <String>['-C', empty.path, 'init', '-q']);
    final before = await snapshots.take(chat, empty.path);
    File(p.join(empty.path, 'a')).writeAsStringSync('a');
    final after = await snapshots.take(chat, empty.path);
    expect((await snapshots.changes(chat, empty.path, before, after)).keys, <String>['a']);
  });

  test('a linked worktree has snapshots of its own files', () async {
    final tree = p.join(store.parent.path, 'worktree');
    repo.git(<String>['worktree', 'add', '-q', '-b', 'other', tree]);
    final before = await snapshots.take(chat, tree);
    File(p.join(tree, 'dirty.txt')).writeAsStringSync('agent');
    final after = await snapshots.take(chat, tree);
    expect((await snapshots.changes(chat, tree, before, after)).keys, <String>['dirty.txt']);
  });

  test('missing names the versions that are no longer kept', () async {
    repo.write('dirty.txt', 'mine\n');
    final files = await filesIn(await take(), <String>{'dirty.txt', 'kept.txt'});
    expect(await snapshots.missing(chat, repo.root, files.values), isEmpty);

    snapshots.forget(chat);

    expect(await snapshots.missing(chat, repo.root, files.values), <SnapshotFile>{
      files['dirty.txt']!,
    });
  });

  test('a slow git is stopped, and the snapshot fails', () async {
    final script = File(p.join(store.parent.path, 'git'))
      ..writeAsStringSync('#!/bin/sh\nexec sleep 20\n');
    Process.runSync('chmod', <String>['+x', script.path]);
    final slow = GitSnapshots(
      git: GitCommand(
        environment: ShellEnvironment(<String, String>{
          'PATH': '${store.parent.path}:/usr/bin:/bin',
        }),
      ),
      folder: store.path,
      timeout: const Duration(milliseconds: 200),
    );
    final clock = Stopwatch()..start();
    await expectLater(slow.take(chat, repo.root), throwsA(isA<Exception>()));
    expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('a new snapshot keeps what it still needs from an old one', () async {
    repo.write('dirty.txt', 'mine\n');
    final tree = await take();
    final old = DateTime.now().subtract(const Duration(days: 40));
    for (final file in store.listSync(recursive: true).whereType<File>()) {
      file.setLastModifiedSync(old);
    }
    expect(await take(), tree);

    snapshots.prune(olderThan: const Duration(days: 30));

    final files = await filesIn(tree, <String>{'dirty.txt'});
    expect(await snapshots.missing(chat, repo.root, files.values), isEmpty);
  });

  test('prune removes what is older than the limit and nothing else', () async {
    repo.write('dirty.txt', 'mine\n');
    final tree = await take();
    snapshots.prune(olderThan: const Duration(days: 30));
    expect(await filesIn(tree, <String>{'dirty.txt'}), hasLength(1));
    for (final file in store.listSync(recursive: true).whereType<File>()) {
      file.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 31)));
    }
    snapshots.prune(olderThan: const Duration(days: 30));
    expect(store.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('prune deletes the oldest of too much, but nothing a turn may be writing', () async {
    final small = GitSnapshots(
      git: GitCommand(environment: environment),
      folder: store.path,
      maxBytes: 2500,
    );
    File file(String name, int minutes) => File(p.join(small.folderOf(chat), name))
      ..createSync(recursive: true)
      ..writeAsBytesSync(List<int>.filled(1000, 0))
      ..setLastModifiedSync(DateTime.now().subtract(Duration(minutes: minutes)));
    final files = <File>[file('a', 60), file('b', 50), file('c', 40), file('d', 1)];

    small.prune(olderThan: const Duration(days: 30));
    expect(<bool>[for (final f in files) f.existsSync()], <bool>[false, false, true, true]);

    files.addAll(<File>[file('e', 1), file('f', 1)]);
    small.prune(olderThan: const Duration(days: 30));
    expect(<bool>[for (final f in files.skip(2)) f.existsSync()], <bool>[false, true, true, true]);
  });

  test('a repository inside without a commit does not stop the snapshots', () async {
    Process.runSync('git', <String>['init', '-q', repo.path('nested')]);
    repo.write('nested/x.txt', 'x');
    final before = await take();
    repo.write('new.txt', 'new');
    final changes = await snapshots.changes(chat, repo.root, before, await take());
    expect(changes.keys, <String>['new.txt']);
  });

  test('a rename that only changes case is taken back', () async {
    final before = await take();
    File(repo.path('gone.txt')).renameSync(repo.path('GONE.txt'));
    // As a turn that uses `git mv`: git knows the new name.
    repo.git(<String>['mv', '-f', 'kept.txt', 'KEPT.txt']);
    final current = await snapshots.current(chat, repo.root, <String>{'kept.txt', 'KEPT.txt'});
    expect(current.keys, <String>['KEPT.txt']);
    expect(await takeBack(before), isEmpty);
    expect(<String>[
      for (final e in Directory(repo.root).listSync()) p.basename(e.path),
    ], containsAll(<String>['kept.txt']));
    expect(repo.read('kept.txt'), 'kept\n');
  });

  test('a link to a folder or to nothing becomes the old link again', () async {
    repo
      ..write('folder/x.txt', 'x')
      ..link('one', 'kept.txt')
      ..link('two', 'kept.txt')
      ..commit();
    final before = await take();
    repo
      ..remove('one')
      ..remove('two')
      ..link('one', 'folder')
      ..link('two', 'nowhere');
    expect(await takeBack(before), isEmpty);
    expect(Link(repo.path('one')).targetSync(), 'kept.txt');
    expect(Link(repo.path('two')).targetSync(), 'kept.txt');
    expect(repo.read('folder/x.txt'), 'x');
  });

  test('an empty folder makes place for the file', () async {
    final before = await take();
    repo.remove('gone.txt');
    Directory(repo.path('gone.txt')).createSync();
    expect(await takeBack(before), isEmpty);
    expect(repo.read('gone.txt'), 'delete me\n');
  });

  test('a filter that never ends fails the restore before anything changes', () async {
    repo
      ..git(<String>['config', 'filter.stuck.smudge', 'sleep 5; cat'])
      ..write('.gitattributes', 'gone.txt filter=stuck\n')
      ..commit();
    final impatient = GitSnapshots(
      git: GitCommand(environment: environment),
      folder: store.path,
      restoreTimeout: const Duration(milliseconds: 300),
    );
    final before = await take();
    repo.write('gone.txt', 'agent\n');
    final target = await filesIn(before, <String>{'gone.txt'});
    await expectLater(
      impatient.write(chat, repo.root, target: target, now: await now(<String>['gone.txt'])),
      throwsA(isA<TimeoutException>()),
    );
    expect(repo.read('gone.txt'), 'agent\n');
  });
}
