import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat_draft/models/chat_draft.dart';

/// The unsent messages of the chats.
abstract interface class IChatDraftsRepository {
  /// What chat [sessionId] has; an empty draft when there is none.
  Future<ChatDraft> read(int sessionId);

  /// Keeps [draft] for chat [sessionId]; an empty one takes away what was kept. A chat that was
  /// deleted keeps nothing.
  Future<void> write(int sessionId, ChatDraft draft);
}

/// [IChatDraftsRepository] with the text in the database. Images and files are kept in memory: they
/// can be large, and the files can be gone after a restart.
final class ChatDraftsRepositoryImpl implements IChatDraftsRepository {
  /// Creates the repository.
  ChatDraftsRepositoryImpl({required this._database});

  final AppDatabase _database;
  final Map<int, ChatDraft> _attached = <int, ChatDraft>{};

  @override
  Future<ChatDraft> read(int sessionId) async {
    final row = await (_database.select(
      _database.chatDraftsTable,
    )..where((d) => d.sessionId.equals(sessionId))).getSingleOrNull();
    final attached = _attached[sessionId];
    return ChatDraft(
      text: row?.content ?? '',
      images: attached?.images ?? const [],
      files: attached?.files ?? const [],
    );
  }

  @override
  Future<void> write(int sessionId, ChatDraft draft) async {
    if (draft.images.isEmpty && draft.files.isEmpty) {
      _attached.remove(sessionId);
    } else {
      _attached[sessionId] = draft;
    }
    if (draft.text.trim().isEmpty) {
      await (_database.delete(
        _database.chatDraftsTable,
      )..where((d) => d.sessionId.equals(sessionId))).go();
      return;
    }
    await _database.transaction(() async {
      final chat = await (_database.select(
        _database.sessionsTable,
      )..where((s) => s.id.equals(sessionId))).getSingleOrNull();
      if (chat == null) {
        _attached.remove(sessionId);
        return;
      }
      await _database
          .into(_database.chatDraftsTable)
          .insertOnConflictUpdate(
            ChatDraftsTableCompanion.insert(sessionId: Value<int>(sessionId), content: draft.text),
          );
    });
  }
}
