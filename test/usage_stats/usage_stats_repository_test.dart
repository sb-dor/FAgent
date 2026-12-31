import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/usage_stats/data/usage_stats_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase database;
  setUp(() => database = AppDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  Future<int> project(String name, {int? parentId}) => database
      .into(database.projectsTable)
      .insert(
        ProjectsTableCompanion.insert(path: '/$name', name: name, parentId: Value<int?>(parentId)),
      );
  Future<int> chat(int projectId) => database
      .into(database.sessionsTable)
      .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));
  var seq = 0;
  Future<void> event(int chat, DateTime at, Object? payload, {String kind = 'system'}) => database
      .into(database.sessionEventsTable)
      .insert(
        SessionEventsTableCompanion.insert(
          sessionId: chat,
          seq: ++seq,
          origin: 'app',
          kind: kind,
          payload: jsonEncode(payload),
          createdAt: Value<DateTime>(at),
        ),
      );
  Map<String, Object?> end(int total) => <String, Object?>{
    'type': 'turn_end',
    'usage': <String, Object?>{'inputTokens': total, 'outputTokens': 0, 'totalTokens': total},
  };

  test('the turns since a moment; copies count for their project, copied turns once', () async {
    final shop = await project('shop');
    final copy = await project('shop-copy', parentId: shop);
    final (first, second) = (await chat(shop), await chat(copy));
    final at = DateTime(2026, 3, 2, 10);
    await event(first, at, end(10));
    // The same turn in a copy of the chat, and another one of the same size.
    await event(second, at, end(10));
    await event(second, at.add(const Duration(minutes: 1)), end(10));
    await event(first, DateTime(2026), end(99));
    await event(first, at, <String, Object?>{'type': 'turn_end', 'stopReason': 'cancelled'});
    await event(first, at, <String, Object?>{'type': 'note', 'usage': end(5)['usage']});
    await event(first, at, end(7), kind: SessionEventKind.prompt);

    final turns = await UsageStatsRepositoryImpl(database: database)
        .turns(since: DateTime(2026, 3));
    expect(turns.map((turn) => (turn.projectId, turn.project, turn.usage.total)), <Object?>[
      (shop, 'shop', 10),
      (shop, 'shop', 10),
    ]);
    expect(turns.first.at, at);
  });
}
