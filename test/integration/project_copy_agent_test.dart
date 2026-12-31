// Opt-in: two chats of one project with the real Codex at once, one of them in its own copy.
//
//   FLUTTER_AGENT_TEST=1 flutter test --tags agent test/integration/project_copy_agent_test.dart
//
// Needs network, Node.js 22+ and a signed-in Codex; it spends three small turns. CODEX_TEST_MODEL
// picks a model of the account.
@Tags(<String>['agent'])
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/chat_queue/queued_chats.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/_core/git/git_worktrees.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files.dart';
import 'package:flutter_code_agent/project_copy/data/project_copy_repository.dart';
import 'package:flutter_code_agent/project_copy_deletion/data/project_copy_deletion_repository.dart';
import 'package:flutter_code_agent/project_copy_merge/data/project_copy_merge_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/test_repository.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final enabled = Platform.environment['FLUTTER_AGENT_TEST'] == '1';

  test(
    'codex works in the project and in a copy at once, and the copy comes back',
    () async {
      final project = TestRepository.create()..git(<String>['branch', '-M', 'main']);
      final folder = Directory.systemTemp.createTempSync('copy_agent').resolveSymbolicLinksSync();
      final environment = await ShellEnvironment.resolve();
      final database = AppDatabase(NativeDatabase.memory());
      final hub = AgentHub(
        database: database,
        environment: environment,
        agents: <String, AgentDefinition>{'codex': AgentDefinition.codex},
        setupTimeout: const Duration(minutes: 3),
        sessionDefaults: (_) async => <String, String>{'mode': 'agent'},
      );
      final git = GitCommand(environment: environment);
      final operations = GitOperations(environment: environment);
      final worktrees = GitWorktrees(operations: operations, folder: folder);
      addTearDown(() async {
        await hub.dispose();
        await operations.dispose();
        await database.close();
        project.delete();
        Directory(folder).deleteSync(recursive: true);
      });
      final projectId = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: project.root, name: 'app'));
      Future<int> newChat() => database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'codex'));
      final here = await newChat();
      final there = await newChat();

      final copies = ProjectCopyRepositoryImpl(
        database: database,
        hub: hub,
        git: git,
        operations: operations,
        worktrees: worktrees,
        flutter: (_) => null,
        stopApp: (_) async {},
        unsavedFiles: (_) => 0,
      );
      final made = await copies.make(there);
      const task = 'Create the file answer.txt here with the output of `pwd` in it, nothing else.';
      await copies.nameBranch(made.projectId, task);
      final row = await (database.select(
        database.projectsTable,
      )..where((row) => row.id.equals(made.projectId))).getSingle();
      debugPrint('copy: ${row.path} on ${row.branch}');

      Future<void> work(int chat) async {
        final live = await hub.session(chat);
        if (Platform.environment['CODEX_TEST_MODEL'] case final model?) {
          await hub.prompt(chat, 'Reply with OK only.');
          await hub.setConfigOption(chat, 'model', model);
        }
        await hub.prompt(chat, task).timeout(const Duration(minutes: 4));
        expect(live.status.value, SessionStatus.idle);
      }

      await Future.wait(<Future<void>>[work(here), work(there)]);

      final copy = TestRepository.open(row.path);
      expect(project.read('answer.txt').trim(), project.root);
      expect(copy.read('answer.txt').trim(), row.path);

      // The file of the project is in the way until it is gone.
      copy.commit();
      final merges = ProjectCopyMergeRepositoryImpl(
        database: database,
        hub: hub,
        git: git,
        operations: operations,
        unsavedFiles: _NoUnsaved(),
      );
      final blocked = await merges.look(made.projectId);
      expect(blocked.inTheWay, <String>['answer.txt']);
      File(p.join(project.root, 'answer.txt')).deleteSync();
      final merge = await merges.look(made.projectId);
      expect(merge.isReady, isTrue);
      await merges.merge(made.projectId, merge);
      expect(project.read('answer.txt').trim(), row.path);

      final deletion = ProjectCopyDeletionRepositoryImpl(
        database: database,
        hub: hub,
        git: git,
        operations: operations,
        worktrees: worktrees,
        stopApp: (_) async {},
        queuedChats: _NoQueues(),
        runningCommands: () => const <int>{},
      );
      final seen = await deletion.look(made.projectId);
      expect(seen[made.projectId]!.ownCommits, 0);
      await deletion.delete(made.projectId, seen);
      expect(Directory(row.path).existsSync(), isFalse);
      expect(project.git(<String>['branch', '--format=%(refname:short)']).trim(), 'main');
    },
    skip: enabled ? false : 'Talks to the real Codex; set FLUTTER_AGENT_TEST=1',
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

final class _NoQueues implements IQueuedChats {
  @override
  final ValueNotifier<bool> isWaiting = ValueNotifier<bool>(false);

  @override
  Set<int> get sessionIds => const <int>{};

  @override
  void discard(int sessionId) {}

  @override
  void dispose() {}
}

final class _NoUnsaved with ChangeNotifier implements IUnsavedFiles {
  @override
  int count({int? projectId}) => 0;

  @override
  Future<bool> saveAll({int? projectId}) async => true;

  @override
  void discard(int projectId) {}
}
