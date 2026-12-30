import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/git/git_worktrees.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/project_copy/data/project_copy_repository.dart';
import 'package:flutter_code_agent/project_copy/models/project_copy_exception.dart';
import 'package:flutter_code_agent/sessions/data/sessions_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/test_repository.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late TestRepository repo;
  late Directory home;
  late File flutter;
  late AppDatabase database;
  late AgentHub hub;
  late GitOperations operations;
  late ProjectCopyRepositoryImpl repository;
  late int projectId;
  late List<int> stopped;
  late int unsaved;

  Future<int> addProject(String path, {String name = 'My App'}) => database
      .into(database.projectsTable)
      .insert(
        ProjectsTableCompanion.insert(path: path, name: name, isFlutter: const Value<bool>(true)),
      );

  Future<int> addChat(int project, {String? acpSessionId}) => database
      .into(database.sessionsTable)
      .insert(
        SessionsTableCompanion.insert(
          projectId: project,
          agentId: 'claude',
          acpSessionId: Value<String?>(acpSessionId),
        ),
      );

  Future<ProjectRow> project(int id) =>
      (database.select(database.projectsTable)..where((row) => row.id.equals(id))).getSingle();

  Future<int> projectOf(int chat) async => (await (database.select(
    database.sessionsTable,
  )..where((row) => row.id.equals(chat))).getSingle()).projectId;

  Future<int> projects() async => (await database.select(database.projectsTable).get()).length;

  List<String> branches() => repo
      .git(<String>['branch', '--format=%(refname:short)'])
      .split('\n')
      .where((name) => name.isNotEmpty)
      .toList();

  List<String> folders() => Directory('${home.path}/copies').existsSync()
      ? <String>[
          for (final entity in Directory('${home.path}/copies').listSync(recursive: true))
            if (entity is Directory) entity.path,
        ]
      : const <String>[];

  setUp(() async {
    repo = TestRepository.create()
      ..git(<String>['branch', '-M', 'main'])
      ..write(
        '.gitignore',
        '*.g.dart\nbuild/\n.dart_tool/\n.env\n.claude/settings.local.json\n.fvm/\n',
      )
      ..write('pubspec.yaml', 'name: app\n')
      ..commit();
    home = Directory(
      Directory.systemTemp.createTempSync('project_copy_test').resolveSymbolicLinksSync(),
    );
    // Writes what it was called with and where; `fail` next to it makes it fail.
    flutter = File('${home.path}/flutter')
      ..writeAsStringSync(
        '#!/bin/sh\n'
        'echo "\$PWD \$*" >> "${home.path}/calls"\n'
        'if [ -f "${home.path}/fail" ]; then echo "no version of foo"; exit 1; fi\n',
      );
    Process.runSync('chmod', <String>['+x', flutter.path]);
    database = AppDatabase(NativeDatabase.memory());
    final environment = ShellEnvironment(Platform.environment);
    hub = AgentHub(database: database, environment: environment);
    operations = GitOperations(environment: environment);
    stopped = <int>[];
    unsaved = 0;
    repository = ProjectCopyRepositoryImpl(
      database: database,
      hub: hub,
      git: GitCommand(environment: environment),
      operations: operations,
      worktrees: GitWorktrees(operations: operations, folder: '${home.path}/copies'),
      flutter: (_) => flutter.path,
      stopApp: (id) async => stopped.add(id),
      unsavedFiles: (_) => unsaved,
    );
    projectId = await addProject(repo.root);
  });

  tearDown(() async {
    await operations.dispose();
    await hub.dispose();
    await database.close();
    repo.delete();
    home.deleteSync(recursive: true);
  });

  group('make', () {
    test('gives the chat a folder with the last commit on its own branch', () async {
      repo.write('dirty.txt', 'v2, not committed\n');
      final chat = await addChat(projectId);

      final copy = await repository.make(chat);

      expect(copy.warning, isNull);
      expect(await projectOf(chat), copy.projectId);
      final row = await project(copy.projectId);
      expect(row.path, '${home.path}/copies/my-app-$projectId/1');
      expect(row.name, 'My App');
      expect(row.isFlutter, isTrue);
      expect(row.parentId, projectId);
      expect(row.branch, 'flarness/chat-1');
      expect(row.baseCommit, repo.git(<String>['rev-parse', 'HEAD']).trim());
      expect(File('${row.path}/dirty.txt').readAsStringSync(), 'v1\n');
      expect(repo.read('dirty.txt'), 'v2, not committed\n');
      expect(File('${home.path}/calls').readAsStringSync(), '${row.path} pub get\n');
    });

    test('brings the files a copy cannot work without', () async {
      repo
        ..write('lib/a.g.dart', 'generated')
        ..write('build/b.g.dart', 'x')
        ..write('.dart_tool/c.dart', 'x')
        ..write('notes.txt', 'not ignored')
        ..write('.claude/settings.local.json', '{}')
        ..write('.env', 'KEY=1')
        ..write('.fvm/release', 'x')
        ..link('.fvm/flutter_sdk', home.path);
      final chat = await addChat(projectId);

      final path = (await project((await repository.make(chat)).projectId)).path;

      expect(File('$path/lib/a.g.dart').readAsStringSync(), 'generated');
      expect(File('$path/.claude/settings.local.json').existsSync(), isTrue);
      expect(Link('$path/.fvm/flutter_sdk').targetSync(), home.path);
      for (final left in <String>['build', '.dart_tool', 'notes.txt', '.env']) {
        expect(FileSystemEntity.typeSync('$path/$left'), FileSystemEntityType.notFound);
      }
    });

    test('.worktreeinclude adds files that git ignores, and only those', () async {
      repo
        ..write('.worktreeinclude', '.env\nnotes.txt\n')
        ..write('.env', 'KEY=1')
        ..write('packages/a/.env', 'KEY=2')
        ..write('notes.txt', 'not ignored')
        ..write('name with ünicode "and" quotes/.env', 'KEY=3');
      final chat = await addChat(projectId);

      final path = (await project((await repository.make(chat)).projectId)).path;

      expect(File('$path/.env').readAsStringSync(), 'KEY=1');
      expect(File('$path/packages/a/.env').readAsStringSync(), 'KEY=2');
      expect(File('$path/name with ünicode "and" quotes/.env').readAsStringSync(), 'KEY=3');
      expect(File('$path/notes.txt').existsSync(), isFalse);
    });

    test('a repository inside the project is not looked into', () async {
      repo.write('.gitignore', '*.g.dart\n/nested/\n');
      TestRepository.init(repo.path('nested')).write('x.g.dart', 'x');
      final chat = await addChat(projectId);

      final path = (await project((await repository.make(chat)).projectId)).path;

      expect(Directory('$path/nested').existsSync(), isFalse);
    });

    test('a project in a folder of its repository, reached through a link', () async {
      repo
        ..write('apps/shop/pubspec.yaml', 'name: shop\n')
        ..commit()
        ..write('apps/shop/lib/a.g.dart', 'x');
      Link('${home.path}/link').createSync(repo.root);
      final shop = await addProject('${home.path}/link/apps/shop', name: 'shop');
      final chat = await addChat(shop);

      final row = await project((await repository.make(chat)).projectId);

      expect(row.path, '${home.path}/copies/shop-$shop/1/apps/shop');
      expect(File('${row.path}/lib/a.g.dart').existsSync(), isTrue);
      expect(File('${home.path}/calls').readAsStringSync(), '${row.path} pub get\n');
    });

    test('a number that is taken by a folder or a branch is skipped', () async {
      Directory('${home.path}/copies/my-app-$projectId/1').createSync(recursive: true);
      repo.git(<String>['branch', 'flarness/chat-2']);
      final chat = await addChat(projectId);

      final row = await project((await repository.make(chat)).projectId);

      expect(p.basename(row.path), '3');
      expect(row.branch, 'flarness/chat-3');
    });

    test('the number of a copy whose folder is gone stays taken', () async {
      final first = await repository.make(await addChat(projectId));
      await repository.nameBranch(first.projectId, 'Fix it');
      Directory((await project(first.projectId)).path).deleteSync(recursive: true);

      final second = await repository.make(await addChat(projectId));

      expect((await project(second.projectId)).path, '${home.path}/copies/my-app-$projectId/2');
    });

    test('two chats at once get a copy each', () async {
      final first = await addChat(projectId);
      final second = await addChat(projectId);

      final copies = await <Future<MadeCopy>>[repository.make(first), repository.make(second)].wait;

      final paths = <String>{for (final copy in copies) (await project(copy.projectId)).path};
      expect(paths, hasLength(2));
    });

    test('keeps the run arguments and the chosen app', () async {
      await database
          .into(database.runConfigsTable)
          .insert(
            RunConfigsTableCompanion.insert(
              projectId: projectId,
              flavor: const Value<String?>('dev'),
              selectedApp: const Value<String?>('apps/shop'),
            ),
          );
      await database
          .into(database.runConfigsTable)
          .insert(
            RunConfigsTableCompanion.insert(
              projectId: projectId,
              appFolder: const Value<String>('apps/shop'),
              extraArgs: const Value<String>('-v'),
            ),
          );
      final chat = await addChat(projectId);

      final copy = await repository.make(chat);

      final rows = await (database.select(
        database.runConfigsTable,
      )..where((row) => row.projectId.equals(copy.projectId))).get();
      expect(rows, hasLength(2));
      expect(rows.singleWhere((row) => row.appFolder == '').flavor, 'dev');
      expect(rows.singleWhere((row) => row.appFolder == '').selectedApp, 'apps/shop');
      expect(rows.singleWhere((row) => row.appFolder == 'apps/shop').extraArgs, '-v');
    });

    test('without git, or without a commit, there is nothing to copy', () async {
      final plain = Directory('${home.path}/plain')..createSync();
      final empty = Directory('${home.path}/empty')..createSync();
      Process.runSync('git', <String>['init', '-q', empty.path]);
      repo.write('new/pubspec.yaml', 'name: fresh\n');

      for (final (path, reason) in <(String, NoCopyReason)>[
        (plain.path, NoCopyReason.noGit),
        (empty.path, NoCopyReason.noCommit),
        (repo.path('new'), NoCopyReason.noCommit),
      ]) {
        final chat = await addChat(await addProject(path));
        await expectLater(
          repository.make(chat),
          throwsA(isA<NoCopyException>().having((error) => error.reason, 'reason', reason)),
        );
      }
      expect(folders(), isEmpty);
      expect(branches(), <String>['main']);
    });

    test('git fails: nothing is left behind and the chat stays', () async {
      repo
        ..write('.git/hooks/post-checkout', '#!/bin/sh\necho "the hook says no" >&2\nexit 1\n')
        ..executable('.git/hooks/post-checkout', on: true);
      final chat = await addChat(projectId);

      await expectLater(
        repository.make(chat),
        throwsA(
          isA<GitFailedException>().having(
            (error) => error.output,
            'output',
            contains('the hook says no'),
          ),
        ),
      );

      expect(folders(), isEmpty);
      expect(branches(), <String>['main']);
      expect(repo.git(<String>['worktree', 'list']).trim().split('\n'), hasLength(1));
      expect(await projects(), 1);
      expect(await projectOf(chat), projectId);
    });

    test('pub get fails: the copy stays and says why', () async {
      File('${home.path}/fail').createSync();
      final chat = await addChat(projectId);

      final copy = await repository.make(chat);

      expect(copy.warning, contains('no version of foo'));
      expect(await projectOf(chat), copy.projectId);
    });

    test('a chat with an agent session keeps its folder', () async {
      final chat = await addChat(projectId, acpSessionId: 's1');

      await expectLater(repository.make(chat), throwsA(isA<ChatBusyException>()));
      expect(folders(), isEmpty);
    });

    test('a chat deleted meanwhile leaves no copy behind', () async {
      final chat = await addChat(projectId);
      final making = repository.make(chat);
      await (database.delete(database.sessionsTable)..where((row) => row.id.equals(chat))).go();

      await expectLater(making, throwsA(anything));
      expect(folders(), isEmpty);
      expect(branches(), <String>['main']);
      expect(await projects(), 1);
    });
  });

  group('leave', () {
    late int chat;
    late int copyId;
    late String path;

    setUp(() async {
      chat = await addChat(projectId);
      copyId = (await repository.make(chat)).projectId;
      path = (await project(copyId)).path;
    });

    test('puts the chat back and removes the empty copy', () async {
      await repository.leave(chat);

      expect(await projectOf(chat), projectId);
      expect(await projects(), 1);
      expect(folders(), isEmpty);
      expect(branches(), <String>['main']);
      expect(stopped, <int>[copyId]);
    });

    test('a copy with changes stays, with its chat', () async {
      File('$path/new.txt').writeAsStringSync('work');

      await expectLater(repository.leave(chat), throwsA(isA<CopyHasWorkException>()));

      expect(await projectOf(chat), copyId);
      expect(File('$path/new.txt').existsSync(), isTrue);
      expect(stopped, isEmpty);
    });

    test('a copy with a local file of its own stays, with its chat', () async {
      File(p.join(path, '.env')).writeAsStringSync('A=2');
      await expectLater(repository.leave(chat), throwsA(isA<CopyHasWorkException>()));
      expect(await projectOf(chat), copyId);
    });

    test('a copy with a commit stays, with its chat', () async {
      Process.runSync('git', <String>['-C', path, 'commit', '-q', '--allow-empty', '-m', 'work']);

      await expectLater(repository.leave(chat), throwsA(isA<CopyHasWorkException>()));
      expect(await projectOf(chat), copyId);
    });

    test('a copy with files that are not saved stays, with its chat', () async {
      unsaved = 1;

      await expectLater(repository.leave(chat), throwsA(isA<CopyHasWorkException>()));
      expect(await projectOf(chat), copyId);
    });

    test('a copy another chat works in stays', () async {
      final other = await addChat(copyId);

      await repository.leave(chat);

      expect(await projectOf(chat), projectId);
      expect(await projectOf(other), copyId);
      expect(Directory(path).existsSync(), isTrue);
    });

    test('a chat with an agent session stays', () async {
      final started = await addChat(copyId, acpSessionId: 's1');

      await expectLater(repository.leave(started), throwsA(isA<ChatBusyException>()));
    });
  });

  group('nameBranch', () {
    late int copyId;
    late String path;

    setUp(() async {
      copyId = (await repository.make(await addChat(projectId))).projectId;
      path = (await project(copyId)).path;
    });

    String current() =>
        '${Process.runSync('git', <String>['-C', path, 'branch', '--show-current']).stdout}'.trim();

    test('names it by the first message', () async {
      await repository.nameBranch(copyId, 'Экран корзины');

      expect(current(), 'flarness/ekran-korziny');
      expect((await project(copyId)).branch, 'flarness/ekran-korziny');
    });

    test('a taken name gets a number', () async {
      repo
        ..git(<String>['branch', 'flarness/fix-it'])
        ..git(<String>['branch', 'flarness/fix-it-2']);

      await repository.nameBranch(copyId, 'Fix it');

      expect(current(), 'flarness/fix-it-3');
    });

    test('is named once', () async {
      await repository.nameBranch(copyId, 'Fix it');
      await repository.nameBranch(copyId, 'And another thing');

      expect(current(), 'flarness/fix-it');
    });

    test('a message without words, or another branch checked out, changes nothing', () async {
      await repository.nameBranch(copyId, '?!');
      expect(current(), 'flarness/chat-1');

      Process.runSync('git', <String>['-C', path, 'switch', '-qc', 'mine']);
      await repository.nameBranch(copyId, 'Fix it');
      expect(current(), 'mine');
      expect((await project(copyId)).branch, 'flarness/chat-1');
    });

    test('a project keeps its branch', () async {
      await repository.nameBranch(projectId, 'Fix it');

      expect(branches(), <String>['flarness/chat-1', 'main']);
    });
  });
}
