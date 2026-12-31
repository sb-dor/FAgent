import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/database/database.dart';

/// The messages the user sent before.
abstract interface class IPromptHistoryRepository {
  /// The texts sent in the chats of project [projectId], of the project it is a copy of and of its
  /// copies: the latest first, each once, at most [limit].
  Future<List<String>> sent(int projectId, {int limit = 500});
}

/// [IPromptHistoryRepository] over the journal of the chats.
final class PromptHistoryRepositoryImpl implements IPromptHistoryRepository {
  /// Creates the repository.
  PromptHistoryRepositoryImpl({required this._database});

  /// How many rows are read at a time: a message can hold pictures.
  static const int _batch = 100;

  final AppDatabase _database;

  @override
  Future<List<String>> sent(int projectId, {int limit = 500}) async {
    final projects = _database.projectsTable;
    final project = await (_database.select(
      projects,
    )..where((p) => p.id.equals(projectId))).getSingleOrNull();
    if (project == null) return const <String>[];
    final root = project.parentId ?? project.id;

    final events = _database.sessionEventsTable;
    final sessions = _database.sessionsTable;
    final texts = <String>{};
    for (var offset = 0; ; offset += _batch) {
      final query =
          _database.selectOnly(events).join(<Join<HasResultSet, dynamic>>[
              innerJoin(sessions, sessions.id.equalsExp(events.sessionId), useColumns: false),
              innerJoin(projects, projects.id.equalsExp(sessions.projectId), useColumns: false),
            ])
            ..addColumns(<Expression<Object>>[events.payload])
            ..where(
              events.kind.equals(SessionEventKind.prompt) &
                  (projects.id.equals(root) | projects.parentId.equals(root)),
            )
            ..orderBy(<OrderingTerm>[
              OrderingTerm.desc(events.createdAt),
              OrderingTerm.desc(events.id),
            ])
            ..limit(_batch, offset: offset);
      final rows = await query.get();
      for (final row in rows) {
        final text = _textOf(row.read(events.payload)!);
        if (text.isEmpty) continue;
        texts.add(text);
        if (texts.length == limit) return texts.toList();
      }
      if (rows.length < _batch) return texts.toList();
    }
  }

  /// What the user wrote in the journaled prompt [payload].
  static String _textOf(String payload) => switch (jsonDecode(payload)) {
    {'prompt': final List<Object?> blocks} => <String>[
      for (final block in blocks)
        if (block case {'type': 'text', 'text': final String text}) text,
    ].join().trim(),
    _ => '',
  };
}
