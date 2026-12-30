import 'package:drift/drift.dart' show Value;
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat_fork/data/chat_fork_repository.dart';

/// An [IChatForkRepository] without an agent: a fork is a new row.
final class MemoryChatForkRepository implements IChatForkRepository {
  /// Creates the repository on [database].
  MemoryChatForkRepository(this.database);

  /// Where the chats are.
  final AppDatabase database;

  /// [fork] waits for it.
  Future<void>? gate;

  /// Thrown by [fork] when set.
  Exception? error;

  /// The `(sessionId, title)` of every [fork].
  final List<(int, String)> forks = <(int, String)>[];

  @override
  Future<int> fork(int sessionId, {required String title, bool isAside = false}) async {
    forks.add((sessionId, title));
    await gate;
    if (error case final error?) throw error;
    final source = await (database.select(
      database.sessionsTable,
    )..where((s) => s.id.equals(sessionId))).getSingle();
    return database
        .into(database.sessionsTable)
        .insert(
          SessionsTableCompanion.insert(
            projectId: source.projectId,
            agentId: source.agentId,
            acpSessionId: const Value<String?>('fork'),
            title: Value<String>(title),
            sideOf: Value<int?>(isAside ? sessionId : null),
          ),
        );
  }
}
