import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/chat_queue/queued_chats.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/database/project_settings.dart';
import 'package:flutter_code_agent/_core/pub_workspace/pub_workspace.dart';
import 'package:flutter_code_agent/_core/utils/expected_exception.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:path/path.dart' as p;

/// A project cannot be removed while an agent works in one of its chats.
final class ProjectBusyException extends ExpectedException {
  /// Creates the exception for project [projectId].
  const ProjectBusyException(this.projectId);

  /// The project that was not removed.
  final int projectId;

  @override
  String toString() => 'ProjectBusyException: an agent works in a chat of project $projectId';
}

/// [openPath] refused to open a path: it is not absolute or nothing is there.
final class OpenPathRefusedException extends ExpectedException {
  /// Creates the exception for [path].
  const OpenPathRefusedException(this.path);

  /// The path that was not opened.
  final String path;

  @override
  String toString() => 'OpenPathRefusedException: $path is not an existing absolute path';
}

/// Runs an executable to completion; `Process.run` unless a test replaces it.
typedef ProcessRunner = Future<ProcessResult> Function(String executable, List<String> arguments);

/// Projects in the sidebar.
abstract interface class IProjectsRepository {
  /// Every project and every copy, most recently opened first. Closes when cancelled.
  Stream<List<Project>> watchProjects();

  /// Forgets project [projectId]; its chats and their events are deleted with it, and so are the
  /// messages queued in those chats. The folder on disk stays.
  ///
  /// Throws [ProjectBusyException], and deletes nothing, while an agent works in one of its chats:
  /// the agent would go on editing files with no chat to answer its permission requests, and the
  /// journal of the chat could no longer be written.
  Future<void> remove(int projectId);

  /// Shows [path] in Finder.
  Future<void> reveal(String path);

  /// Opens the file at [path] in the default text editor. Never runs it: `open <path>` would start
  /// an `.app` or a `.command` file an agent created.
  ///
  /// Throws [OpenPathRefusedException], and starts nothing, when [path] is not absolute or does
  /// not exist.
  Future<void> openPath(String path);

  /// Remembers that the app offered its rules to project [projectId], so it does not ask again.
  Future<void> markRulesOffered(int projectId);

  /// Whether the project folder at [path] is a pub workspace root without an app of its own, a
  /// monorepo members can be added to.
  Future<bool> isMonorepo(String path);
}

/// Drift-backed [IProjectsRepository].
final class ProjectsRepositoryImpl implements IProjectsRepository {
  /// Creates the repository.
  ProjectsRepositoryImpl({
    required this._database,
    required this._hub,
    required this._queuedChats,
    this._runProcess = Process.run,
  });

  final AppDatabase _database;
  final AgentHub _hub;
  final IQueuedChats _queuedChats;
  final ProcessRunner _runProcess;

  @override
  Stream<List<Project>> watchProjects() =>
      (_database.select(_database.projectsTable)
            ..orderBy(<OrderClauseGenerator<$ProjectsTableTable>>[
              (p) => OrderingTerm.desc(
                coalesce<DateTime>(<Expression<DateTime>>[p.lastOpenedAt, p.createdAt]),
              ),
            ]))
          .watch()
          .map((rows) {
            final byId = <int, ProjectRow>{for (final row in rows) row.id: row};
            return <Project>[
              for (final row in rows) Project.fromRow(row, parent: byId[row.parentId]),
            ];
          });

  // The foreign keys cascade (`PRAGMA foreign_keys = ON`): chats and events go with the project.
  @override
  Future<void> remove(int projectId) async {
    final chats = await (_database.select(
      _database.sessionsTable,
    )..where((s) => s.projectId.equals(projectId))).get();
    if (chats.any((chat) => _hub.opened(chat.id)?.status.value.isBusy ?? false)) {
      throw ProjectBusyException(projectId);
    }
    await (_database.delete(_database.projectsTable)..where((p) => p.id.equals(projectId))).go();
    // A paused queue would otherwise stay forever and keep the quit question asking.
    for (final chat in chats) {
      _queuedChats.discard(chat.id);
    }
  }

  @override
  Future<void> reveal(String path) async {
    final result = await _runProcess('open', <String>['-R', path]);
    if (result.exitCode != 0) {
      throw ProcessException('open', <String>['-R', path], '${result.stderr}', result.exitCode);
    }
  }

  @override
  Future<void> markRulesOffered(int projectId) async {
    final id = await settingsProjectId(_database, projectId);
    await (_database.update(_database.projectsTable)..where((p) => p.id.equals(id))).write(
      const ProjectsTableCompanion(rulesOffered: Value<bool>(true)),
    );
  }

  @override
  Future<bool> isMonorepo(String path) async => isPubMonorepo(path);

  @override
  Future<void> openPath(String path) async {
    if (!p.isAbsolute(path) || FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
      throw OpenPathRefusedException(path);
    }
    final arguments = <String>['-t', path];
    final result = await _runProcess('open', arguments);
    if (result.exitCode != 0) {
      throw ProcessException('open', arguments, '${result.stderr}', result.exitCode);
    }
  }
}
