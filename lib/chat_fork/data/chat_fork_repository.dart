import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:l/l.dart';

/// Copies chats.
abstract interface class IChatForkRepository {
  /// Makes a new chat in the project of chat [sessionId] that goes on from its end: the same agent,
  /// context, history, settings and choice of skills. It is named [title]; returns its id.
  ///
  /// Throws, and leaves no chat behind, when the agent works in the chat ([AgentBusyException]),
  /// cannot copy it ([ForkNotSupportedException]) or fails.
  Future<int> fork(int sessionId, {required String title});
}

/// Drift and AgentHub backed [IChatForkRepository].
final class ChatForkRepositoryImpl implements IChatForkRepository {
  /// Creates the repository.
  ChatForkRepositoryImpl({required this._database, required this._hub});

  final AppDatabase _database;
  final AgentHub _hub;

  @override
  Future<int> fork(int sessionId, {required String title}) async {
    // The hub looks again; this one keeps the new chat from showing for a moment.
    if (_hub.opened(sessionId)?.status.value.isBusy ?? false) throw const AgentBusyException();
    final id = await _insertCopy(sessionId);
    try {
      await _hub.fork(sessionId, into: id);
    } on Object {
      await _delete(id);
      rethrow;
    }
    // Named last: a chat the app left half way (it was closed) does not look like a fork.
    await (_database.update(
      _database.sessionsTable,
    )..where((s) => s.id.equals(id))).write(SessionsTableCompanion(title: Value<String>(title)));
    return id;
  }

  /// The empty chat, with the skills chosen in chat [sessionId]: the agent session gets them.
  Future<int> _insertCopy(int sessionId) => _database.transaction(() async {
    final source = await (_database.select(
      _database.sessionsTable,
    )..where((s) => s.id.equals(sessionId))).getSingle();
    final id = await _database
        .into(_database.sessionsTable)
        .insert(
          SessionsTableCompanion.insert(projectId: source.projectId, agentId: source.agentId),
        );
    final skills = await (_database.select(
      _database.chatSkillStatesTable,
    )..where((s) => s.sessionId.equals(sessionId))).get();
    for (final skill in skills) {
      await _database.into(_database.chatSkillStatesTable).insert(skill.copyWith(sessionId: id));
    }
    return id;
  });

  Future<void> _delete(int id) async {
    try {
      await (_database.delete(_database.sessionsTable)..where((s) => s.id.equals(id))).go();
    } on Object catch (error) {
      // The failure of the fork is what the user should see.
      l.w('ChatFork | could not delete the unfinished chat $id: $error');
    }
  }
}
