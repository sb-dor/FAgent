import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files_exception.dart';
import 'package:flutter_code_agent/turn_files/data/git_snapshots.dart';
import 'package:flutter_code_agent/turn_files/data/git_turn_files_observer.dart';
import 'package:flutter_code_agent/turn_restore/data/turn_restore_repository.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_preview.dart';
import 'package:flutter_code_agent/turn_restore/models/turn_restore_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_repository.dart';

void main() {
  late ShellEnvironment environment;
  late TestRepository repo;
  late AppDatabase database;
  late AgentHub hub;
  late GitSnapshots snapshots;
  late GitTurnFilesObserver observer;
  late _Unsaved unsaved;
  late TurnRestoreRepositoryImpl repository;
  late LiveSession chat;
  late int projectId;

  setUpAll(() async => environment = await ShellEnvironment.resolve());

  setUp(() async {
    repo = TestRepository.create();
    addTearDown(repo.delete);
    final store = Directory.systemTemp.createTempSync('restore_store');
    addTearDown(() => store.deleteSync(recursive: true));
    database = AppDatabase(NativeDatabase.memory());
    hub = AgentHub(database: database, environment: environment);
    addTearDown(() async {
      await hub.dispose();
      await database.close();
    });
    final git = GitCommand(environment: environment);
    snapshots = GitSnapshots(git: git, folder: store.path);
    observer = GitTurnFilesObserver(git: git, snapshots: snapshots);
    unsaved = _Unsaved();
    repository = TurnRestoreRepositoryImpl(
      database: database,
      hub: hub,
      git: git,
      snapshots: snapshots,
      unsavedFiles: unsaved,
    );
    projectId = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(name: 'app', path: repo.root));
    final id = await database
        .into(database.sessionsTable)
        .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));
    chat = await hub.session(id);
  });

  /// A turn of the chat that does [action]; returns the `seq` of its files.
  Future<int> turn(void Function() action) async {
    final before = await observer.beforeTurn(chat);
    action();
    final payload = await observer.afterTurn(chat, before);
    final event = await chat.store.addDurable(
      SessionEventOrigin.app,
      SessionEventKind.turnFiles,
      payload!,
    );
    return event.seq;
  }

  Set<String> selected(RestorePreview preview) => <String>{
    for (final entry in preview.entries)
      if (entry.selected) entry.path,
  };

  /// Restores what is selected at first.
  Future<Map<String, String>> restore(int seq) async {
    final preview = await repository.preview(chat.id, seq);
    return repository.restore(preview, selected(preview));
  }

  test('takes back the turn and all later ones', () async {
    repo.write('dirty.txt', 'mine\n');
    final status = repo.status();
    final first = await turn(() => repo.write('dirty.txt', 'agent 1\n'));
    await turn(
      () => repo
        ..write('dirty.txt', 'agent 2\n')
        ..write('lib/new.dart', 'new')
        ..remove('gone.txt'),
    );

    final preview = await repository.preview(chat.id, first);
    expect(
      <(String, RestoreKind)>[for (final e in preview.entries) (e.path, e.kind)],
      <Object>[
        ('dirty.txt', RestoreKind.revert),
        ('gone.txt', RestoreKind.recreate),
        ('lib/new.dart', RestoreKind.delete),
      ],
    );
    expect(await repository.restore(preview, selected(preview)), isEmpty);

    expect(repo.read('dirty.txt'), 'mine\n');
    expect(repo.status(), status);
  });

  test('takes back only the chosen turn when it is the last one', () async {
    await turn(() => repo.write('dirty.txt', 'agent 1\n'));
    final second = await turn(() => repo.write('dirty.txt', 'agent 2\n'));
    await restore(second);
    expect(repo.read('dirty.txt'), 'agent 1\n');
  });

  test('only the selected files are touched', () async {
    final seq = await turn(
      () => repo
        ..write('dirty.txt', 'agent\n')
        ..write('kept.txt', 'agent\n'),
    );
    final preview = await repository.preview(chat.id, seq);
    await repository.restore(preview, <String>{'kept.txt'});
    expect(repo.read('kept.txt'), 'kept\n');
    expect(repo.read('dirty.txt'), 'agent\n');
  });

  test('a file the user edited after the turn is marked and stays', () async {
    final seq = await turn(
      () => repo
        ..write('dirty.txt', 'agent\n')
        ..write('kept.txt', 'agent\n'),
    );
    repo.write('dirty.txt', 'mine\n');
    final preview = await repository.preview(chat.id, seq);
    expect(preview.entries.first.changedSince, isTrue);
    await repository.restore(preview, selected(preview));
    expect(repo.read('dirty.txt'), 'mine\n');
    expect(repo.read('kept.txt'), 'kept\n');
  });

  test('the journal says what was restored, and the file has its status', () async {
    repo.write('dirty.txt', 'mine\n');
    final seq = await turn(
      () => repo
        ..write('dirty.txt', 'agent\n')
        ..write('new.txt', 'new')
        ..write('kept.txt', 'agent\n'),
    );
    await restore(seq);
    final event = chat.store.events.last;
    expect(event.kind, SessionEventKind.restoredFiles);
    expect(event.payload['root'], repo.root);
    final files = (event.payload['files']! as List<Object?>).cast<Map<String, Object?>>();
    expect(
      <Object?>[for (final file in files) (file['path'], file['status'])],
      <Object>[('dirty.txt', ' M'), ('kept.txt', 'clean'), ('new.txt', 'clean')],
    );
    expect(files.last['before'], isNotNull);
    expect(files.last['after'], isNull);
  });

  test('undo of a restore, and a restore after it', () async {
    final first = await turn(() => repo.write('dirty.txt', 'agent 1\n'));
    await turn(() => repo.write('new.txt', 'agent 2'));
    await restore(first);
    expect(repo.exists('new.txt'), isFalse);

    final undo = await repository.preview(chat.id, chat.store.events.last.seq);
    expect(undo.isLast, isTrue);
    await repository.restore(undo, selected(undo));
    expect(repo.read('dirty.txt'), 'agent 1\n');
    expect(repo.read('new.txt'), 'agent 2');

    await restore(first);
    expect(repo.read('dirty.txt'), 'v1\n');
    expect(repo.exists('new.txt'), isFalse);
  });

  test('an older turn after a newer one was taken back', () async {
    final first = await turn(() => repo.write('dirty.txt', 'agent 1\n'));
    final second = await turn(() => repo.write('dirty.txt', 'agent 2\n'));
    await restore(second);
    final preview = await repository.preview(chat.id, first);
    expect(preview.entries.single.changedSince, isFalse);
    expect(preview.isLast, isFalse);
    await repository.restore(preview, selected(preview));
    expect(repo.read('dirty.txt'), 'v1\n');
  });

  test('a file that changed after the list was made stops the restore', () async {
    final seq = await turn(
      () => repo
        ..write('dirty.txt', 'agent\n')
        ..write('kept.txt', 'agent\n'),
    );
    final preview = await repository.preview(chat.id, seq);
    repo.write('dirty.txt', 'mine\n');
    await expectLater(
      repository.restore(preview, selected(preview)),
      throwsA(isA<FilesChangedException>()),
    );
    expect(repo.read('dirty.txt'), 'mine\n');
    expect(repo.read('kept.txt'), 'agent\n');
    expect(chat.store.events.last.kind, SessionEventKind.turnFiles);
  });

  test('a later turn without snapshots is counted', () async {
    final seq = await turn(() => repo.write('dirty.txt', 'agent\n'));
    await chat.store.addDurable(
      SessionEventOrigin.app,
      SessionEventKind.turnFiles,
      <String, Object?>{'root': repo.root, 'files': const <Object?>[]},
    );
    expect((await repository.preview(chat.id, seq)).unknownTurns, 1);
  });

  test('a file that could not be restored is named in the journal and the result', () async {
    repo
      ..write('.gitignore', '*.log\n')
      ..write('a', 'file')
      ..commit();
    final seq = await turn(
      () => repo
        ..remove('a')
        ..write('a/b.txt', 'b')
        ..write('kept.txt', 'agent'),
    );
    repo.write('a/keep.log', 'mine');

    expect((await restore(seq)).keys, <String>['a']);

    expect(chat.store.events.last.payload['failed'], <Object?>[
      <String, Object?>{'path': 'a', 'reason': 'There is a folder'},
    ]);
    expect(repo.read('kept.txt'), 'kept\n');
  });

  test('a turn copied by a fork has no snapshots here', () async {
    repo.write('dirty.txt', 'mine\n');
    final seq = await turn(() => repo.write('dirty.txt', 'agent\n'));
    final own = chat.store.events.singleWhere((event) => event.seq == seq);
    final copy = await chat.store.addDurable(own.origin, own.kind, <String, Object?>{
      ...own.payload,
      'copied': true,
    });
    await expectLater(
      repository.preview(chat.id, copy.seq),
      throwsA(isA<SnapshotsGoneException>()),
    );
  });

  test('snapshots that are gone say so', () async {
    repo.write('dirty.txt', 'mine\n');
    final seq = await turn(() => repo.write('dirty.txt', 'agent\n'));
    snapshots.forget(chat.id);
    await expectLater(repository.preview(chat.id, seq), throwsA(isA<SnapshotsGoneException>()));
  });

  group('nobody loses their work', () {
    test('files that were ignored before the turn are not its creation', () async {
      repo
        ..write('.gitignore', '.env\nbuild/\n*.log\n')
        ..commit()
        ..write('.env', 'secret')
        ..write('build/out.txt', 'built')
        ..write('forced.log', 'log');
      final seq = await turn(
        () => repo
          ..write('.gitignore', '*.log\n')
          ..git(<String>['add', '-f', 'forced.log'])
          ..write('new.txt', 'new'),
      );

      final preview = await repository.preview(chat.id, seq);
      expect(<String>[for (final e in preview.entries) e.path], <String>['.gitignore', 'new.txt']);
      expect(await restore(seq), isEmpty);
      expect(repo.read('.env'), 'secret');
      expect(repo.read('build/out.txt'), 'built');
      expect(repo.read('forced.log'), 'log');
      expect(repo.exists('new.txt'), isFalse);
    });

    test('files of a repository inside the project are not the creation of a turn', () async {
      TestRepository.init(repo.path('nested'));
      final seq = await turn(() {
        repo
          ..removeFolder('nested/.git')
          ..write('new.txt', 'new');
      });
      final preview = await repository.preview(chat.id, seq);
      expect(<String>[for (final e in preview.entries) e.path], <String>['new.txt']);
    });

    test('a file the turn only began to ignore is what it was', () async {
      repo.write('.env', 'secret');
      final seq = await turn(() => repo.write('.gitignore', '.env\n'));
      final preview = await repository.preview(chat.id, seq);
      expect(<String>[for (final e in preview.entries) e.path], <String>['.gitignore']);
    });

    test('what changed while another chat worked too is marked', () async {
      final other = await hub.session(
        await database
            .into(database.sessionsTable)
            .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude')),
      );
      final otherBefore = await observer.beforeTurn(other);
      final seq = await turn(() => repo.write('dirty.txt', 'whose?\n'));
      await observer.afterTurn(other, otherBefore);
      final alone = await turn(() => repo.write('kept.txt', 'agent\n'));

      expect(selected(await repository.preview(chat.id, seq)), <String>{'kept.txt'});
      expect(selected(await repository.preview(chat.id, alone)), <String>{'kept.txt'});
    });

    test('a turn that began during another one is marked, and so is that one', () async {
      final other = await hub.session(
        await database
            .into(database.sessionsTable)
            .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude')),
      );
      final before = await observer.beforeTurn(chat);
      final otherBefore = await observer.beforeTurn(other);
      repo.write('dirty.txt', 'other\n');
      expect((await observer.afterTurn(other, otherBefore))?['shared'], isTrue);
      expect((await observer.afterTurn(chat, before))?['shared'], isTrue);
    });

    test('content a filter drops comes back, and with the undo too', () async {
      repo
        ..git(<String>['config', 'filter.team.clean', 'sed s/TEAM=.*/TEAM=none/'])
        ..write('.gitattributes', '*.pbxproj filter=team\n')
        ..write('a.pbxproj', 'v1 TEAM=none\n')
        ..commit()
        ..write('a.pbxproj', 'v1 TEAM=ABC\n')
        ..git(<String>['add', 'a.pbxproj']);
      expect(repo.status(), isEmpty);
      final seq = await turn(() => repo.write('a.pbxproj', 'v2 TEAM=XYZ\n'));

      expect(await restore(seq), isEmpty);
      expect(repo.read('a.pbxproj'), 'v1 TEAM=ABC\n');
      expect(await restore(chat.store.events.last.seq), isEmpty);
      expect(repo.read('a.pbxproj'), 'v2 TEAM=XYZ\n');
    });

    test('a later edit a filter drops is marked', () async {
      repo
        ..git(<String>['config', 'filter.team.clean', 'sed s/TEAM=.*/TEAM=none/'])
        ..write('.gitattributes', '*.pbxproj filter=team\n')
        ..write('a.pbxproj', 'v1 TEAM=none\n')
        ..commit();
      final seq = await turn(() => repo.write('a.pbxproj', 'v2 TEAM=none\n'));
      expect(selected(await repository.preview(chat.id, seq)), <String>{'a.pbxproj'});
      repo.write('a.pbxproj', 'v2 TEAM=MINE\n');
      expect(selected(await repository.preview(chat.id, seq)), isEmpty);
    });

    test('names git knows with other capitals than the disk come back', () async {
      repo
        ..write('lib/Widgets/a.dart', 'a')
        ..write('Foo.dart', 'foo')
        ..commit();
      Directory(repo.path('lib/Widgets')).renameSync(repo.path('lib/widgets'));
      File(repo.path('Foo.dart')).renameSync(repo.path('foo.dart'));
      expect(repo.status(), isEmpty);
      final seq = await turn(
        () => repo
          ..write('lib/widgets/a.dart', 'agent')
          ..write('lib/widgets/new.dart', 'new')
          ..write('foo.dart', 'agent'),
      );
      final preview = await repository.preview(chat.id, seq);
      expect(
        <Object>[for (final e in preview.entries) (e.path, e.kind, e.selected)],
        <Object>[
          ('Foo.dart', RestoreKind.revert, true),
          ('lib/Widgets/a.dart', RestoreKind.revert, true),
          ('lib/Widgets/new.dart', RestoreKind.delete, true),
        ],
      );
      expect(await repository.restore(preview, selected(preview)), isEmpty);
      expect(repo.read('lib/widgets/a.dart'), 'a');
      expect(repo.read('foo.dart'), 'foo');
      expect(repo.exists('lib/widgets/new.dart'), isFalse);
      expect(repo.status(), isEmpty);
    }, skip: Platform.isLinux ? 'The disk tells a.txt from A.txt' : false);

    test('a rename that only changes capitals: restore, undo, restore', () async {
      final seq = await turn(() => repo.git(<String>['mv', 'kept.txt', 'Kept.txt']));
      List<String> names() => <String>[
        for (final entity in Directory(repo.root).listSync())
          if (entity.path.toLowerCase().endsWith('kept.txt')) entity.path.split('/').last,
      ];
      expect(names(), <String>['Kept.txt']);
      expect(await restore(seq), isEmpty);
      expect(names(), <String>['kept.txt']);
      expect(await restore(chat.store.events.last.seq), isEmpty);
      expect(names(), <String>['Kept.txt']);
      expect(await restore(seq), isEmpty);
      expect(names(), <String>['kept.txt']);
      expect(repo.read('kept.txt'), 'kept\n');
    });

    test('line ends of a file git would convert come back', () async {
      repo
        ..git(<String>['config', 'core.autocrlf', 'input'])
        ..write('windows.txt', 'one\r\ntwo\r\n');
      final seq = await turn(() => repo.write('windows.txt', 'agent\r\n'));
      expect(await restore(seq), isEmpty);
      expect(repo.read('windows.txt'), 'one\r\ntwo\r\n');
      expect(await restore(chat.store.events.last.seq), isEmpty);
      expect(repo.read('windows.txt'), 'agent\r\n');
    });

    test('a git that fails after the files are back does not lose the undo', () async {
      final seq = await turn(() => repo.write('dirty.txt', 'agent\n'));
      final preview = await repository.preview(chat.id, seq);
      final broken = Directory.systemTemp.createTempSync('broken_git');
      addTearDown(() => broken.deleteSync(recursive: true));
      final git = environment.which('git');
      File('${broken.path}/git')
        ..writeAsStringSync(
          '#!/bin/sh\nfor a in "\$@"; do [ "\$a" = status ] && exit 1; done\nexec "$git" "\$@"\n',
        )
        ..setLastModifiedSync(DateTime.now());
      Process.runSync('chmod', <String>['+x', '${broken.path}/git']);
      final failing = TurnRestoreRepositoryImpl(
        database: database,
        hub: hub,
        git: GitCommand(
          environment: ShellEnvironment(<String, String>{
            ...environment.variables,
            'PATH': '${broken.path}:${environment.variables['PATH']}',
          }),
        ),
        snapshots: snapshots,
        unsavedFiles: unsaved,
      );

      expect(await failing.restore(preview, selected(preview)), isEmpty);
      expect(repo.read('dirty.txt'), 'v1\n');
      expect(chat.store.events.last.kind, SessionEventKind.restoredFiles);
    });

    test('an edit made while the versions are prepared stops the restore', () async {
      repo
        ..git(<String>['config', 'filter.slow.smudge', 'sleep 1; cat'])
        ..write('.gitattributes', 'gone.txt filter=slow\n')
        ..commit();
      final seq = await turn(
        () => repo
          ..write('dirty.txt', 'agent\n')
          ..remove('gone.txt'),
      );
      final preview = await repository.preview(chat.id, seq);
      final restoring = repository.restore(preview, selected(preview));
      Future<void>.delayed(
        const Duration(milliseconds: 600),
        () => repo.write('dirty.txt', 'mine\n'),
      ).ignore();
      await expectLater(restoring, throwsA(isA<FilesChangedException>()));
      expect(repo.read('dirty.txt'), 'mine\n');
      expect(repo.exists('gone.txt'), isFalse);
    });

    test('a turn in another work tree of the folder is counted, not mixed in', () async {
      repo.write('app/only.txt', 'inner');
      final seq = await turn(() => repo.write('dirty.txt', 'agent\n'));
      await chat.store.addDurable(
        SessionEventOrigin.app,
        SessionEventKind.turnFiles,
        <String, Object?>{...chat.store.events.last.payload, 'root': repo.path('app')},
      );
      final preview = await repository.preview(chat.id, seq);
      expect(preview.unknownTurns, 1);
      expect(<String>[for (final e in preview.entries) e.path], <String>['dirty.txt']);
    });

    test('the permissions of a private file stay', () async {
      repo.write('key.json', 'mine');
      Process.runSync('chmod', <String>['600', repo.path('key.json')]);
      final seq = await turn(() => repo.write('key.json', 'agent'));
      expect(await restore(seq), isEmpty);
      expect(repo.read('key.json'), 'mine');
      expect(FileStat.statSync(repo.path('key.json')).mode & 0x1ff, 0x180);
    });

    test('the index of the user is only read', () async {
      final seq = await turn(() => repo.write('dirty.txt', 'agent\n'));
      // The same content with another date: git status would like to write that down.
      File(repo.path('kept.txt')).setLastModifiedSync(DateTime(2020));
      final before = repo.gitFolderHashes();
      await restore(seq);
      expect(repo.gitFolderHashes(), before);
    });
  });

  test('refused while an agent works or files are unsaved', () async {
    final seq = await turn(() => repo.write('dirty.txt', 'agent\n'));
    final preview = await repository.preview(chat.id, seq);

    unsaved.files = 1;
    await expectLater(repository.preview(chat.id, seq), throwsA(isA<UnsavedFilesException>()));
    await expectLater(
      repository.restore(preview, selected(preview)),
      throwsA(isA<UnsavedFilesException>()),
    );
    unsaved.files = 0;

    chat.status.value = SessionStatus.running;
    await expectLater(
      repository.restore(preview, selected(preview)),
      throwsA(isA<FilesInUseException>()),
    );
    expect(repo.read('dirty.txt'), 'agent\n');
    chat.status.value = SessionStatus.idle;
  });
}

final class _Unsaved extends ChangeNotifier implements IUnsavedFiles {
  int files = 0;

  @override
  int count({int? projectId}) => files;

  @override
  void discard(int projectId) {}

  @override
  Future<bool> saveAll({int? projectId}) async => true;
}
