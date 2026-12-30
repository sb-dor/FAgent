import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/agent_sessions/models/agent_session_list.dart';
import 'package:l/l.dart';

/// Finds the sessions agents keep, and makes chats of them.
abstract interface class IAgentSessionsRepository {
  /// The sessions the agents [agentIds] keep for the folder of project [projectId], without those
  /// that are a chat already. An agent that fails is named in the answer.
  Future<AgentSessionList> sessions(int projectId, List<String> agentIds);

  /// Makes a chat in project [projectId] that goes on with [listed]; returns its id. A session that
  /// has become a chat meanwhile gives that chat.
  ///
  /// Throws, and leaves no chat behind, when the agent cannot open the session.
  Future<int> adopt(int projectId, ListedSession listed);
}

/// Drift and AgentHub backed [IAgentSessionsRepository].
final class AgentSessionsRepositoryImpl implements IAgentSessionsRepository {
  /// Creates the repository.
  AgentSessionsRepositoryImpl({required this._database, required this._hub});

  final AppDatabase _database;
  final AgentHub _hub;

  @override
  Future<AgentSessionList> sessions(int projectId, List<String> agentIds) async {
    final project = await (_database.select(
      _database.projectsTable,
    )..where((p) => p.id.equals(projectId))).getSingle();
    final failures = <String, Object>{};
    final answers = await Future.wait(<Future<List<ListedSession>>>[
      for (final agentId in agentIds)
        _hub
            .agentSessions(agentId, project.path)
            .then(
              (sessions) => <ListedSession>[
                for (final session in sessions) (agentId: agentId, session: session),
              ],
              onError: (Object error, StackTrace stackTrace) {
                l.w('AgentSessions | $agentId did not list its sessions: $error', stackTrace);
                failures[agentId] = error;
                return const <ListedSession>[];
              },
            ),
    ]);
    // By the session alone: two agents of the list can be the same program with the same store. The
    // set grows with the list, so each session is in it once.
    final known = <String?>{
      for (final chat in await _database.select(_database.sessionsTable).get()) chat.acpSessionId,
    };
    final never = DateTime(0);
    return AgentSessionList(
      sessions: <ListedSession>[
        for (final listed in answers.expand((sessions) => sessions))
          if (known.add(listed.session.id)) listed,
      ]..sort((a, b) => (b.session.updatedAt ?? never).compareTo(a.session.updatedAt ?? never)),
      failures: failures,
    );
  }

  @override
  Future<int> adopt(int projectId, ListedSession listed) async {
    final (:agentId, :session) = listed;
    final chat =
        await (_database.select(_database.sessionsTable)
              ..where((s) => s.acpSessionId.equals(session.id))
              ..limit(1))
            .getSingleOrNull();
    if (chat != null) return chat.id;
    final id = await _database
        .into(_database.sessionsTable)
        .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: agentId));
    try {
      await _hub.adopt(session.id, into: id, title: session.title);
    } on Object {
      await _delete(id);
      rethrow;
    }
    return id;
  }

  Future<void> _delete(int id) async {
    try {
      await (_database.delete(_database.sessionsTable)..where((s) => s.id.equals(id))).go();
    } on Object catch (error) {
      // The failure of the agent is what the user should see.
      l.w('AgentSessions | could not delete the unfinished chat $id: $error');
    }
  }
}
