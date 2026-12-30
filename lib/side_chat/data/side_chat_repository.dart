import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/chat_queue/queued_chats.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat_fork/data/chat_fork_repository.dart';

/// Copies of chats for a side question: they know the chat, and the chat learns nothing of them.
abstract interface class ISideChatRepository {
  /// Makes a side chat of chat [sessionId], named [title]; returns its id. No list shows it.
  ///
  /// Throws what [IChatForkRepository.fork] throws.
  Future<int> open(int sessionId, {required String title});

  /// Deletes side chat [sideId], once its agent has stopped. A chat that was kept stays.
  Future<void> close(int sideId);

  /// Makes side chat [sideId] a chat like any other.
  Future<void> keep(int sideId);

  /// Deletes the side chats an earlier run of the app left.
  Future<void> deleteLeftovers();
}

/// Drift and AgentHub backed [ISideChatRepository].
final class SideChatRepositoryImpl implements ISideChatRepository {
  /// Creates the repository.
  SideChatRepositoryImpl({
    required this._database,
    required this._hub,
    required this._queuedChats,
    required this._forks,
  });

  final AppDatabase _database;
  final AgentHub _hub;
  final IQueuedChats _queuedChats;
  final IChatForkRepository _forks;

  @override
  Future<int> open(int sessionId, {required String title}) =>
      _forks.fork(sessionId, title: title, isAside: true);

  @override
  Future<void> close(int sideId) async {
    // First: a queued message would start the next turn.
    _queuedChats.discard(sideId);
    if (_hub.opened(sideId) case final live?) await _stop(live);
    final deleted = await (_database.delete(
      _database.sessionsTable,
    )..where((s) => s.id.equals(sideId) & s.sideOf.isNotNull())).go();
    // It has a copy of the whole chat: not to be kept for every question.
    if (deleted > 0) await _hub.drop(sideId);
  }

  /// Completes when the agent does nothing in [live] any more, and nothing is written about it. An
  /// agent that never stops keeps its chat until the app starts again.
  Future<void> _stop(LiveSession live) async {
    final stopped = Completer<void>();
    void look() {
      final status = live.status.value;
      if (!status.isBusy) {
        if (!stopped.isCompleted) stopped.complete();
      } else if (status == SessionStatus.running || status == SessionStatus.awaitingPermission) {
        _hub.cancel(live.id).ignore();
      }
    }

    live.status.addListener(look);
    look();
    await stopped.future;
    // Disposed with the app, it has no listeners to take away.
    if (live.status.value != SessionStatus.disposed) live.status.removeListener(look);
    await live.turn;
  }

  @override
  Future<void> keep(int sideId) =>
      (_database.update(_database.sessionsTable)..where((s) => s.id.equals(sideId))).write(
        const SessionsTableCompanion(sideOf: Value<int?>(null)),
      );

  @override
  Future<void> deleteLeftovers() =>
      (_database.delete(_database.sessionsTable)..where((s) => s.sideOf.isNotNull())).go();
}
