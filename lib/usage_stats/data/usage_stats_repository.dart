import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_code_agent/usage_stats/models/usage_stats.dart';

/// What the agents used.
abstract interface class IUsageStatsRepository {
  /// The turns that ended at [since] or later and reported their tokens.
  Future<List<TurnRecord>> turns({required DateTime since});
}

/// [IUsageStatsRepository] over the journal of the chats.
final class UsageStatsRepositoryImpl implements IUsageStatsRepository {
  /// Creates the repository.
  UsageStatsRepositoryImpl({required this._database});

  final AppDatabase _database;

  @override
  Future<List<TurnRecord>> turns({required DateTime since}) async {
    final events = _database.sessionEventsTable;
    final sessions = _database.sessionsTable;
    final projects = _database.projectsTable;
    final parents = _database.alias(projects, 'parents');
    final query =
        _database.selectOnly(events).join(<Join<HasResultSet, dynamic>>[
            innerJoin(sessions, sessions.id.equalsExp(events.sessionId), useColumns: false),
            innerJoin(projects, projects.id.equalsExp(sessions.projectId), useColumns: false),
            leftOuterJoin(parents, parents.id.equalsExp(projects.parentId), useColumns: false),
          ])
          ..addColumns(<Expression<Object>>[
            events.createdAt,
            events.payload,
            projects.id,
            projects.name,
            parents.id,
            parents.name,
          ])
          ..where(
            events.kind.equals(SessionEventKind.system) &
                events.createdAt.isBiggerOrEqualValue(since) &
                events.payload.like('%"usage"%'),
          )
          ..orderBy(<OrderingTerm>[OrderingTerm.asc(events.id)]);

    final turns = <TurnRecord>[];
    // A chat made as a copy of another one holds the turns of the first one too.
    final seen = <(DateTime, String)>{};
    for (final row in await query.get()) {
      final at = row.read(events.createdAt)!;
      final payload = row.read(events.payload)!;
      final usage = switch (jsonDecode(payload)) {
        {'type': 'turn_end', 'usage': final Object usage} => TurnUsage.fromJson(usage),
        _ => null,
      };
      if (usage == null || !seen.add((at, payload))) continue;
      turns.add(
        TurnRecord(
          at: at,
          projectId: row.read(parents.id) ?? row.read(projects.id)!,
          project: row.read(parents.name) ?? row.read(projects.name)!,
          usage: usage,
        ),
      );
    }
    return turns;
  }
}
