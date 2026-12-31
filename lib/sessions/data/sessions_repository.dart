import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/chat_queue/queued_chats.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/utils/expected_exception.dart';
import 'package:flutter_code_agent/sessions/models/chat_session.dart';

/// Chats of every project. The ones beside another chat (`sideOf`) are in none of its lists.
abstract interface class ISessionsRepository {
  /// Chats of all projects, most recently active first. Closes when cancelled.
  Stream<List<ChatSession>> watchAllSessions();

  /// Chats of [projectId], most recently active first. Closes when cancelled.
  Stream<List<ChatSession>> watchSessions(int projectId);

  /// Live status of chat [sessionId], or `null` while it was not opened in
  /// this run (it is then `cold`).
  ValueListenable<SessionStatus>? statusOf(int sessionId);

  /// Makes [agentId] run chat [sessionId], which has not started an agent session yet (its first
  /// message was not sent). The next time the chat opens it uses the new agent.
  ///
  /// Throws [ChatBusyException] when the chat already has an agent session or is starting one: its
  /// agent can no longer change.
  Future<void> setAgent(int sessionId, String agentId);

  /// Names chat [sessionId] [title] (trimmed); an empty name changes nothing. The name stays: the
  /// first message and the agent name only a chat the user did not.
  Future<void> rename(int sessionId, String title);

  /// Puts chat [sessionId] above the others of its project, or back among them.
  Future<void> pin(int sessionId, {required bool isPinned});

  /// Puts chat [sessionId] away, without its pin: nothing is deleted, and a message sent in it brings it back.
  ///
  /// Throws [ChatBusyException], and changes nothing, while its agent works, also beside it.
  Future<void> archive(int sessionId);

  /// Brings chat [sessionId] back.
  Future<void> unarchive(int sessionId);

  /// Deletes chat [sessionId] with its history and its queued messages.
  ///
  /// Throws [ChatBusyException], and deletes nothing, while its agent works.
  Future<void> delete(int sessionId);
}

/// A chat was left as it is: its agent is working, or its agent session exists or is starting.
final class ChatBusyException extends ExpectedException {
  /// Creates the exception for chat [sessionId].
  const ChatBusyException(this.sessionId);

  /// The chat that was kept.
  final int sessionId;

  @override
  String toString() => 'ChatBusyException: chat $sessionId is busy with its agent';
}

/// Drift and AgentHub backed [ISessionsRepository].
final class SessionsRepositoryImpl implements ISessionsRepository {
  /// Creates the repository.
  SessionsRepositoryImpl({required this._database, required this._hub, required this._queuedChats});

  final AppDatabase _database;
  final AgentHub _hub;
  final IQueuedChats _queuedChats;

  @override
  Future<void> rename(int sessionId, String title) async {
    final name = title.trim();
    if (name.isEmpty) return;
    await (_database.update(_database.sessionsTable)..where((s) => s.id.equals(sessionId))).write(
      SessionsTableCompanion(title: Value<String>(name), namedAt: Value<DateTime?>(DateTime.now())),
    );
  }

  @override
  Future<void> pin(int sessionId, {required bool isPinned}) =>
      (_database.update(_database.sessionsTable)..where((s) => s.id.equals(sessionId))).write(
        SessionsTableCompanion(pinnedAt: Value<DateTime?>(isPinned ? DateTime.now() : null)),
      );

  @override
  Future<void> archive(int sessionId) async {
    await _withThoseBeside(sessionId);
    await _setArchived(sessionId, DateTime.now());
  }

  @override
  Future<void> unarchive(int sessionId) => _setArchived(sessionId, null);

  Future<void> _setArchived(int sessionId, DateTime? at) =>
      (_database.update(_database.sessionsTable)..where((s) => s.id.equals(sessionId))).write(
        SessionsTableCompanion(
          archivedAt: Value<DateTime?>(at),
          pinnedAt: const Value<DateTime?>(null),
        ),
      );

  /// Chat [sessionId] and its side chats. Throws [ChatBusyException] while an agent works in one.
  Future<List<int>> _withThoseBeside(int sessionId) async {
    final beside = await (_database.select(
      _database.sessionsTable,
    )..where((s) => s.sideOf.equals(sessionId))).get();
    final chats = <int>[sessionId, for (final side in beside) side.id];
    if (chats.any((id) => _hub.opened(id)?.status.value.isBusy ?? false)) {
      throw ChatBusyException(sessionId);
    }
    return chats;
  }

  // The foreign keys cascade (`PRAGMA foreign_keys = ON`): the chat's events go with it.
  @override
  Future<void> delete(int sessionId) async {
    // The side chats go with it, and their agents would write about chats that are gone.
    final going = await _withThoseBeside(sessionId);
    await (_database.delete(_database.sessionsTable)..where((s) => s.id.equals(sessionId))).go();
    // A paused queue would otherwise stay forever and keep the quit question asking.
    going.forEach(_queuedChats.discard);
  }

  @override
  Stream<List<ChatSession>> watchAllSessions() =>
      (_database.select(_database.sessionsTable)
            ..where((s) => s.sideOf.isNull())
            ..orderBy(<OrderClauseGenerator<$SessionsTableTable>>[
              (s) => OrderingTerm.desc(s.updatedAt),
            ]))
          .watch()
          .map((rows) => rows.map(ChatSession.fromRow).toList(growable: false));

  @override
  Stream<List<ChatSession>> watchSessions(int projectId) =>
      (_database.select(_database.sessionsTable)
            ..where((s) => s.projectId.equals(projectId) & s.sideOf.isNull())
            ..orderBy(<OrderClauseGenerator<$SessionsTableTable>>[
              (s) => OrderingTerm.desc(s.updatedAt),
            ]))
          .watch()
          .map((rows) => rows.map(ChatSession.fromRow).toList(growable: false));

  @override
  ValueListenable<SessionStatus>? statusOf(int sessionId) => _hub.opened(sessionId)?.status;

  @override
  Future<void> setAgent(int sessionId, String agentId) async {
    final sessions = _database.sessionsTable;
    final row = await (_database.select(
      sessions,
    )..where((s) => s.id.equals(sessionId))).getSingle();
    if (row.acpSessionId != null) {
      throw ChatBusyException(sessionId);
    }
    if (row.agentId == agentId) return;
    // The first message may already be on its way (the agent session is not stored yet while the
    // agent starts): the hub knows.
    if (!_hub.canChangeAgent(sessionId)) {
      throw ChatBusyException(sessionId);
    }
    // Only while the chat still has no agent session, so the new agent never meets the old one's.
    final changed =
        await (_database.update(sessions)
              ..where((s) => s.id.equals(sessionId) & s.acpSessionId.isNull()))
            .write(SessionsTableCompanion(agentId: Value<String>(agentId)));
    if (changed == 0) {
      throw ChatBusyException(sessionId);
    }
    if (!await _hub.forget(sessionId)) {
      // A prompt got in between: put the agent back unless its session was stored meanwhile.
      await (_database.update(sessions)
            ..where((s) => s.id.equals(sessionId) & s.acpSessionId.isNull()))
          .write(SessionsTableCompanion(agentId: Value<String>(row.agentId)));
      throw ChatBusyException(sessionId);
    }
  }
}
