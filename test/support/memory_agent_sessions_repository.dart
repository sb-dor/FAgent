import 'package:drift/drift.dart' show Value;
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/agent_sessions/data/agent_sessions_repository.dart';
import 'package:flutter_code_agent/agent_sessions/models/agent_session_list.dart';

/// An [IAgentSessionsRepository] without agents: an adopted session is a new row.
final class MemoryAgentSessionsRepository implements IAgentSessionsRepository {
  /// Creates the repository on [database].
  MemoryAgentSessionsRepository(this.database, {this.list = const AgentSessionList()});

  /// Where the chats are.
  final AppDatabase database;

  /// What [sessions] returns.
  AgentSessionList list;

  /// Thrown by [adopt] when set.
  Exception? error;

  /// [adopt] waits for it.
  Future<void>? gate;

  /// The project and the agents of every [sessions].
  final List<(int, List<String>)> asked = <(int, List<String>)>[];

  @override
  Future<AgentSessionList> sessions(int projectId, List<String> agentIds) async {
    asked.add((projectId, agentIds));
    return list;
  }

  @override
  Future<int> adopt(int projectId, ListedSession listed) async {
    await gate;
    if (error case final error?) throw error;
    return database
        .into(database.sessionsTable)
        .insert(
          SessionsTableCompanion.insert(
            projectId: projectId,
            agentId: listed.agentId,
            acpSessionId: Value<String?>(listed.session.id),
            title: Value<String>(listed.session.title),
          ),
        );
  }
}
