import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/turn_files/data/git_command.dart';
import 'package:flutter_code_agent/turn_files/data/git_snapshots.dart';
import 'package:flutter_code_agent/turn_files/data/snapshot_cleanup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late AppDatabase database;
  late GitSnapshots snapshots;
  late SnapshotCleanup cleanup;
  late int project;

  setUp(() async {
    final folder = Directory.systemTemp.createTempSync('cleanup');
    addTearDown(() => folder.deleteSync(recursive: true));
    database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    snapshots = GitSnapshots(
      git: const GitCommand(environment: ShellEnvironment(<String, String>{})),
      folder: folder.path,
    );
    cleanup = SnapshotCleanup(database: database, snapshots: snapshots);
    addTearDown(cleanup.dispose);
    project = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(name: 'app', path: '/app'));
  });

  Future<int> chat() async {
    final id = await database
        .into(database.sessionsTable)
        .insert(SessionsTableCompanion.insert(projectId: project, agentId: 'claude'));
    File(p.join(snapshots.folderOf(id), 'ab', 'object')).createSync(recursive: true);
    return id;
  }

  Future<void> delete(int id) =>
      (database.delete(database.sessionsTable)..where((s) => s.id.equals(id))).go();

  test('start removes the snapshots of chats that are gone, and old ones', () async {
    final kept = await chat();
    final gone = await chat();
    await delete(gone);
    final old = File(p.join(snapshots.folderOf(kept), 'cd', 'old'))
      ..createSync(recursive: true)
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 31)));

    await cleanup.start();

    expect(snapshots.chats(), <int>[kept]);
    expect(old.existsSync(), isFalse);
    expect(File(p.join(snapshots.folderOf(kept), 'ab', 'object')).existsSync(), isTrue);
  });

  test('a deleted chat takes its snapshots with it', () async {
    final kept = await chat();
    final gone = await chat();
    await cleanup.start();
    await delete(gone);
    await cleanup.settled;
    expect(snapshots.chats(), <int>[kept]);
  });

  test('a removed project takes the snapshots of its chats with it', () async {
    await chat();
    await cleanup.start();
    await (database.delete(database.projectsTable)..where((p) => p.id.equals(project))).go();
    await cleanup.settled;
    expect(snapshots.chats(), isEmpty);
  });
}
