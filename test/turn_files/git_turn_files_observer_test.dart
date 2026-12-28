import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/session_event_store.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/turn_files/data/git_command.dart';
import 'package:flutter_code_agent/turn_files/data/git_snapshots.dart';
import 'package:flutter_code_agent/turn_files/data/git_turn_files_observer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory repo;
  late GitTurnFilesObserver observer;

  setUpAll(() async {
    observer = GitTurnFilesObserver(git: GitCommand(environment: await ShellEnvironment.resolve()));
  });

  void git(List<String> arguments) {
    final result = Process.runSync('git', <String>['-C', repo.path, ...arguments]);
    if (result.exitCode != 0) fail('git ${arguments.join(' ')}: ${result.stderr}');
  }

  void write(String path, String content) => File(p.join(repo.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  setUp(() {
    repo = Directory.systemTemp.createTempSync('turn_files_test');
    git(<String>['init', '-q']);
    git(<String>['config', 'user.email', 'test@example.com']);
    git(<String>['config', 'user.name', 'Test']);
    write('kept.txt', 'kept\n');
    write('dirty.txt', 'v1\n');
    write('old_name.txt', 'rename me\n');
    write('gone.txt', 'delete me\n');
    write('bin.dat', 'binary');
    git(<String>['add', '-A']);
    git(<String>['commit', '-qm', 'init']);
  });

  tearDown(() => repo.deleteSync(recursive: true));

  Future<Map<String, String>> changes(void Function() turn) async {
    final before = (await observer.snapshot(repo.path))!;
    turn();
    return <String, String>{
      for (final (path, status) in await observer.changedSince(before)) path: status,
    };
  }

  test('a file already dirty before the turn and edited again counts', () async {
    write('dirty.txt', 'v2\n');
    expect(await changes(() => write('dirty.txt', 'v3\n')), <String, String>{'dirty.txt': ' M'});
  });

  test('a dirty file the turn did not touch does not count', () async {
    write('dirty.txt', 'v2\n');
    expect(await changes(() => write('kept.txt', 'kept\nmore\n')), <String, String>{
      'kept.txt': ' M',
    });
  });

  test('untracked, renamed, deleted and binary files', () async {
    final changed = await changes(() {
      write('lib/new_file.dart', 'void main() {}\n');
      git(<String>['mv', 'old_name.txt', 'new_name.txt']);
      File(p.join(repo.path, 'gone.txt')).deleteSync();
      File(p.join(repo.path, 'bin.dat')).writeAsBytesSync(<int>[0, 1, 2, 255]);
    });
    expect(changed, <String, String>{
      'bin.dat': ' M',
      'gone.txt': ' D',
      'lib/new_file.dart': '??',
      'new_name.txt': 'R ',
    });
  });

  test('a file name with a newline stays one path', () async {
    expect(await changes(() => write('two\nlines.txt', 'x')), <String, String>{
      'two\nlines.txt': '??',
    });
  });

  test('a reverted change is reported as clean', () async {
    write('dirty.txt', 'v2\n');
    expect(await changes(() => git(<String>['checkout', '--', 'dirty.txt'])), <String, String>{
      'dirty.txt': 'clean',
    });
  });

  test(
    'a symlink pointing outside the project is not followed; its target change counts',
    () async {
      final outside = Directory.systemTemp.createTempSync('outside')..createTempSync();
      addTearDown(() => outside.deleteSync(recursive: true));
      final link = Link(p.join(repo.path, 'link'))..createSync(outside.path);
      final changed = await changes(() {
        // Content outside the project changes: not the project's change.
        File(p.join(outside.path, 'secret.txt')).writeAsStringSync('outside');
      });
      expect(
        changed,
        isEmpty,
        reason: 'the link is not followed, so content outside does not count',
      );

      final before = (await observer.snapshot(repo.path))!;
      link.updateSync('/tmp');
      expect((await observer.changedSince(before)).map((c) => c.$1), <String>['link']);
    },
  );

  test('a FIFO does not block the snapshot', () async {
    final fifo = p.join(repo.path, 'pipe');
    expect(Process.runSync('mkfifo', <String>[fifo]).exitCode, 0);
    final before = await observer.snapshot(repo.path).timeout(const Duration(seconds: 10));
    expect(before, isNotNull);
  });

  test('a folder outside git has no snapshot', () async {
    final plain = Directory.systemTemp.createTempSync('no_git');
    addTearDown(() => plain.deleteSync(recursive: true));
    expect(await observer.snapshot(plain.path), isNull);
  });

  test('parseStatus keeps the new path of a rename', () {
    expect(
      GitCommand.parseStatus('R  new.txt\u0000old.txt\u0000?? a b.txt\u0000'),
      <String, String>{'new.txt': 'R ', 'a b.txt': '??'},
    );
  });

  test('turn files carry the git root', () async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final session = LiveSession(
      id: 1,
      agentId: 'claude',
      cwd: repo.path,
      store: await SessionEventStore.open(database, 1),
    );

    final before = await observer.beforeTurn(session);
    write('lib/a.dart', 'void main() {}\n');
    final payload = await observer.afterTurn(session, before);

    expect(payload?['root'], Directory(repo.path).resolveSymbolicLinksSync());
    expect(payload?['files'], <Object?>[
      <String, Object?>{'path': 'lib/a.dart', 'status': '??'},
    ]);
  });

  group('with snapshots', () {
    late Directory store;
    late GitCommand command;
    late LiveSession session;

    setUp(() async {
      store = Directory.systemTemp.createTempSync('turn_snapshots');
      addTearDown(() => store.deleteSync(recursive: true));
      command = GitCommand(environment: await ShellEnvironment.resolve());
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      session = LiveSession(
        id: 1,
        agentId: 'claude',
        cwd: repo.path,
        store: await SessionEventStore.open(database, 1),
      );
    });

    GitTurnFilesObserver withSnapshots({int maxBytes = 1 << 20, Duration? timeout}) =>
        GitTurnFilesObserver(
          git: command,
          snapshots: GitSnapshots(
            git: command,
            folder: store.path,
            timeout: timeout ?? const Duration(seconds: 10),
          ),
          maxSnapshotBytes: maxBytes,
        );

    Future<Map<String, Object?>?> turn(
      GitTurnFilesObserver observer,
      void Function() action,
    ) async {
      final before = await observer.beforeTurn(session);
      action();
      return observer.afterTurn(session, before);
    }

    test('the payload names the snapshots before and after the turn', () async {
      final payload = await turn(withSnapshots(), () => write('dirty.txt', 'v2\n'));
      expect(payload?['before'], matches(RegExp(r'^[0-9a-f]{40}$')));
      expect(payload?['after'], matches(RegExp(r'^[0-9a-f]{40}$')));
      expect(payload?['before'], isNot(payload?['after']));
    });

    test('all steps before a turn share one time limit', () async {
      // Each step alone stays within the limit.
      final bin = Directory.systemTemp.createTempSync('slow_git');
      addTearDown(() => bin.deleteSync(recursive: true));
      final environment = await ShellEnvironment.resolve();
      File(p.join(bin.path, 'git')).writeAsStringSync(
        '#!/bin/sh\nfor a in "\$@"; do case "\$a" in config|check-attr|add) sleep 0.5;; esac; done\n'
        'exec "${environment.which('git')}" "\$@"\n',
      );
      Process.runSync('chmod', <String>['+x', p.join(bin.path, 'git')]);
      final slow = GitCommand(
        environment: ShellEnvironment(<String, String>{
          ...environment.variables,
          'PATH': '${bin.path}:${environment.variables['PATH']}',
        }),
      );
      write('dirty.txt', 'mine\n');
      final payload = await turn(
        GitTurnFilesObserver(
          git: slow,
          snapshots: GitSnapshots(
            git: slow,
            folder: store.path,
            timeout: const Duration(milliseconds: 1200),
          ),
        ),
        () => write('dirty.txt', 'agent\n'),
      );
      expect(payload?['files'], hasLength(1));
      expect(payload, isNot(contains('before')));
    });

    test('files the turn committed itself are listed', () async {
      final payload = await turn(withSnapshots(), () {
        write('dirty.txt', 'v2\n');
        write('lib/new.dart', 'new');
        File(p.join(repo.path, 'gone.txt')).deleteSync();
        git(<String>['add', '-A']);
        git(<String>['commit', '-qm', 'agent']);
      });
      expect(payload?['files'], <Object?>[
        <String, Object?>{'path': 'dirty.txt', 'status': 'M '},
        <String, Object?>{'path': 'gone.txt', 'status': 'D '},
        <String, Object?>{'path': 'lib/new.dart', 'status': 'A '},
      ]);
    });

    test('a turn that changed nothing has no payload', () async {
      write('dirty.txt', 'v2\n');
      expect(await turn(withSnapshots(), () {}), isNull);
    });

    test('a snapshot that fails leaves the list as it is', () async {
      final payload = await turn(
        withSnapshots(timeout: Duration.zero),
        () => write('dirty.txt', 'v2\n'),
      );
      expect(payload?['files'], hasLength(1));
      expect(payload, isNot(contains('before')));
      expect(payload, isNot(contains('after')));
    });

    test('a project with too much that is not committed has no snapshots', () async {
      write('video.mp4', 'x' * 2000);
      final payload = await turn(withSnapshots(maxBytes: 1000), () => write('dirty.txt', 'v2\n'));
      expect(payload?['files'], hasLength(1));
      expect(payload, isNot(contains('before')));
      expect(store.listSync(), isEmpty);
    });
  });
}
