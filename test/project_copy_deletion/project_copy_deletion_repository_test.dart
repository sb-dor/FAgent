import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/chat_queue/queued_chats.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/git/git_worktrees.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/project_copy_deletion/data/project_copy_deletion_repository.dart';
import 'package:flutter_code_agent/project_copy_deletion/models/copy_contents.dart';
import 'package:flutter_code_agent/shell_command/models/command_running_exception.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_repository.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late TestRepository project;
  late TestRepository copy;
  late String folder;
  late String base;
  late AppDatabase database;
  late AgentHub hub;
  late GitOperations operations;
  late List<int> stopped;
  late void Function() onStop;
  late _Queues queues;
  late Set<int> running;
  late ProjectCopyDeletionRepositoryImpl repository;
  late int projectId;
  late int copyId;
  late int chat;

  Future<int> addChat(int projectId) => database
      .into(database.sessionsTable)
      .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));

  Future<int> addCopy(String path, String branch) => database
      .into(database.projectsTable)
      .insert(
        ProjectsTableCompanion.insert(
          path: path,
          name: 'app',
          parentId: Value<int?>(projectId),
          branch: Value<String?>(branch),
          baseCommit: Value<String?>(base),
        ),
      );

  setUp(() async {
    project = TestRepository.create()..git(<String>['branch', '-M', 'main']);
    base = project.git(<String>['rev-parse', 'HEAD']).trim();
    folder = Directory.systemTemp.createTempSync('copy_deletion').resolveSymbolicLinksSync();
    project.git(<String>['worktree', 'add', '-q', '-b', 'flarness/cart', '$folder/app-1/1']);
    copy = TestRepository.open('$folder/app-1/1');
    final environment = ShellEnvironment(Platform.environment);
    database = AppDatabase(NativeDatabase.memory());
    hub = AgentHub(database: database, environment: environment);
    operations = GitOperations(environment: environment);
    stopped = <int>[];
    onStop = () {};
    queues = _Queues();
    running = <int>{};
    repository = ProjectCopyDeletionRepositoryImpl(
      database: database,
      hub: hub,
      git: GitCommand(environment: environment),
      operations: operations,
      worktrees: GitWorktrees(operations: operations, folder: folder),
      stopApp: (id) async {
        stopped.add(id);
        onStop();
      },
      queuedChats: queues,
      runningCommands: () => running,
    );
    projectId = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: project.root, name: 'app'));
    copyId = await addCopy(copy.root, 'flarness/cart');
    chat = await addChat(copyId);
  });

  tearDown(() async {
    await operations.dispose();
    await hub.dispose();
    await database.close();
    Directory(folder).deleteSync(recursive: true);
    if (Directory(project.root).existsSync()) project.delete();
  });

  List<String> branches() =>
      project.git(<String>['branch', '--format=%(refname:short)']).trim().split('\n');
  Future<List<int>> rows() async => <int>[
    for (final row in await database.select(database.projectsTable).get()) row.id,
  ];
  Future<CopyContents> look() async => (await repository.look(copyId))[copyId]!;
  Future<void> delete() async => repository.delete(copyId, await repository.look(copyId));

  void expectDeleted() {
    expect(Directory(copy.root).existsSync(), isFalse);
    expect(project.git(<String>['worktree', 'list']).trim().split('\n'), hasLength(1));
  }

  test('a copy with nothing of its own goes with its branch, its chat and its app', () async {
    final seen = await look();
    expect(seen, CopyContents(branch: 'flarness/cart', head: base, chats: 1));
    expect(seen.losesWork, isFalse);

    await delete();

    expectDeleted();
    expect(branches(), <String>['main']);
    expect(await rows(), <int>[projectId]);
    expect(await database.select(database.sessionsTable).get(), isEmpty);
    expect(stopped, <int>[copyId]);
    expect(queues.discarded, <int>[chat]);
  });

  test('commits that are merged go with their branch', () async {
    copy
      ..write('cart.dart', 'cart')
      ..commit();
    project.git(<String>['merge', '-q', 'flarness/cart']);
    expect((await look()).ownCommits, 0);

    await delete();

    expect(branches(), <String>['main']);
    expect(project.read('cart.dart'), 'cart');
  });

  test('commits that are pushed go with their branch', () async {
    final remote = Directory('$folder/remote.git');
    project
      ..git(<String>['init', '-q', '--bare', remote.path])
      ..git(<String>['remote', 'add', 'origin', remote.path]);
    copy
      ..write('cart.dart', 'cart')
      ..commit()
      ..git(<String>['push', '-q', 'origin', 'flarness/cart']);
    expect((await look()).ownCommits, 0);

    await delete();

    expect(branches(), <String>['main']);
  });

  test('commits that are nowhere else stay on the branch', () async {
    copy
      ..write('cart.dart', 'cart')
      ..commit();
    final head = copy.git(<String>['rev-parse', 'HEAD']);
    expect((await look()).ownCommits, 1);

    await delete();

    expectDeleted();
    expect(project.git(<String>['rev-parse', 'flarness/cart']), head);
  });

  test('commits on no branch get one', () async {
    copy
      ..git(<String>['checkout', '-q', '--detach'])
      ..write('cart.dart', 'cart')
      ..commit();
    final head = copy.git(<String>['rev-parse', 'HEAD']);
    final seen = await look();
    expect(seen.branch, isNull);
    expect(seen.ownCommits, 1);

    await delete();

    expect(project.git(<String>['rev-parse', 'flarness/cart-2']), head);
    expect(branches(), <String>['flarness/cart-2', 'main']);
  });

  test('a branch of the user is left alone', () async {
    copy.git(<String>['checkout', '-q', '-b', 'mine']);

    await delete();

    expect(branches(), <String>['main', 'mine']);
  });

  test('uncommitted files are counted, and go when the user has seen them', () async {
    copy
      ..write('dirty.txt', 'v2')
      ..write('new.txt', 'new');
    final seen = await look();
    expect(seen.uncommitted, 2);
    expect(seen.losesWork, isTrue);

    await delete();

    expectDeleted();
    expect(branches(), <String>['main']);
  });

  test('commits in a submodule that are not pushed are lost', () async {
    final library = TestRepository.init('$folder/library');
    project
      ..git(<String>[
        '-c',
        'protocol.file.allow=always',
        'submodule',
        'add',
        '-q',
        library.root,
        'sub',
      ])
      ..commit();
    copy
      ..git(<String>['merge', '-q', 'main'])
      ..git(<String>['-c', 'protocol.file.allow=always', 'submodule', 'update', '-q', '--init']);
    expect((await look()).losesWork, isFalse);

    TestRepository.open('${copy.root}/sub')
      ..git(<String>['config', 'user.email', 'test@example.com'])
      ..git(<String>['config', 'user.name', 'Test'])
      ..write('new.txt', 'new')
      ..commit();
    copy.commit();
    project.git(<String>['merge', '-q', 'flarness/cart']);

    final seen = await look();
    expect(seen.uncommitted, 0);
    expect(seen.ownCommits, 0);
    expect(seen.submoduleCommits, 1);
    expect(seen.losesWork, isTrue);
  });

  test('local files that are not as in the project are lost', () async {
    project.write('.git/info/exclude', '.env\n*.key\nbuild/\n*.log\n');
    for (final repository in <TestRepository>[project, copy]) {
      repository
        ..write('.worktreeinclude', '*.key\n')
        ..write('.env', 'A=1')
        ..write('app.key', 'key')
        ..commit();
    }
    copy
      ..write('build/.env', 'A=1')
      ..write('run.log', 'log');
    expect((await look()).localFiles, 0);

    copy
      ..write('.env', 'A=2')
      ..write('app.key', 'other')
      ..write('new.key', 'new');
    final seen = await look();
    expect(seen.uncommitted, 0);
    expect(seen.localFiles, 3);
    expect(seen.losesWork, isTrue);
  });

  test('a worktree of the user that is not there right now is left alone', () async {
    project.git(<String>['worktree', 'add', '-q', '-b', 'mine', '$folder/disk']);
    Directory('$folder/disk').renameSync('$folder/away');

    await delete();

    Directory('$folder/away').renameSync('$folder/disk');
    expect(TestRepository.open('$folder/disk').status(), isEmpty);
  });

  test('a file saved while the app stops keeps the copy', () async {
    onStop = () => copy.write('new.txt', 'new');

    await expectLater(delete(), throwsA(isA<CopyChangedException>()));

    expect(copy.read('new.txt'), 'new');
  });

  test('work done since the question keeps everything', () async {
    final seen = await repository.look(copyId);
    copy.write('new.txt', 'new');

    await expectLater(repository.delete(copyId, seen), throwsA(isA<CopyChangedException>()));

    expect(copy.read('new.txt'), 'new');
    expect(await rows(), <int>[projectId, copyId]);
    expect(stopped, isEmpty);
  });

  test('nothing is deleted while a command of its chat runs', () async {
    running.add(chat);
    await expectLater(delete(), throwsA(isA<CommandRunningException>()));
    expect(await rows(), <int>[projectId, copyId]);
    expect(stopped, isEmpty);
  });

  test('nothing is deleted while its agent works', () async {
    final live = await hub.session(chat);
    live.status.value = SessionStatus.running;

    await expectLater(delete(), throwsA(isA<FilesInUseException>()));

    expect(Directory(copy.root).existsSync(), isTrue);
    expect(stopped, isEmpty);
    live.status.value = SessionStatus.idle;
  });

  test('a copy whose folder is gone: the commits stay, the rest is tidied up', () async {
    copy
      ..write('cart.dart', 'cart')
      ..commit();
    Directory(copy.root).deleteSync(recursive: true);
    final seen = await look();
    expect(seen.isGone, isTrue);
    expect(seen.ownCommits, 1);
    expect(seen.losesWork, isFalse);

    await delete();

    expectDeleted();
    expect(branches(), <String>['flarness/cart', 'main']);
    expect(await rows(), <int>[projectId]);
  });

  test('a copy git cannot read can still be deleted', () async {
    project.delete();
    final seen = await look();
    expect(seen.isUnreadable, isTrue);
    expect(seen.losesWork, isTrue);

    await delete();

    expect(Directory(copy.root).existsSync(), isFalse);
    expect(await rows(), <int>[projectId]);
  });

  group('of a project', () {
    late TestRepository second;
    late int secondId;

    setUp(() async {
      project.git(<String>['worktree', 'add', '-q', '-b', 'flarness/two', '$folder/app-1/2']);
      second = TestRepository.open('$folder/app-1/2');
      secondId = await addCopy(second.root, 'flarness/two');
    });

    test('all copies go, the project stays', () async {
      second.write('new.txt', 'new');
      final seen = await repository.look(projectId);
      expect(seen.keys, <int>[copyId, secondId]);
      expect(seen[secondId]!.uncommitted, 1);

      await repository.delete(projectId, seen);

      expectDeleted();
      expect(await rows(), <int>[projectId]);
      expect(branches(), <String>['main']);
      expect(project.exists('kept.txt'), isTrue);
    });

    test('a change in one keeps them all', () async {
      final seen = await repository.look(projectId);
      second.write('new.txt', 'new');

      await expectLater(repository.delete(projectId, seen), throwsA(isA<CopyChangedException>()));

      expect(await rows(), <int>[projectId, copyId, secondId]);
    });

    test('an agent that works in the project keeps them all', () async {
      final live = await hub.session(await addChat(projectId));
      live.status.value = SessionStatus.running;

      await expectLater(
        repository.delete(projectId, await repository.look(projectId)),
        throwsA(isA<FilesInUseException>()),
      );

      expect(await rows(), <int>[projectId, copyId, secondId]);
      live.status.value = SessionStatus.idle;
    });
  });
}

final class _Queues implements IQueuedChats {
  @override
  final ValueNotifier<bool> isWaiting = ValueNotifier<bool>(false);

  final List<int> discarded = <int>[];

  @override
  Set<int> get sessionIds => const <int>{};

  @override
  void discard(int sessionId) => discarded.add(sessionId);

  @override
  void dispose() {}
}
