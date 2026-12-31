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

  /// Remembers that [draft] of chat [sessionId] is to be written soon, for the case that the app
  /// closes before.
  void hold(int sessionId, ChatDraft draft);

  /// Writes what is held. Nothing is written afterwards: the app closes.
  Future<void> close();
}

/// [IChatDraftsRepository] with the text in the database. Images and files are kept in memory: they
/// can be large, and the files can be gone after a restart.
final class ChatDraftsRepositoryImpl implements IChatDraftsRepository {
  /// Creates the repository.
  ChatDraftsRepositoryImpl({required this._database});

  final AppDatabase _database;
  final Map<int, ChatDraft> _attached = <int, ChatDraft>{};
  final Map<int, ChatDraft> _held = <int, ChatDraft>{};
  bool _isClosed = false;

  @override
  Future<ChatDraft> read(int sessionId) async {
    final row = await (_database.select(
      _database.chatDraftsTable,
    )..where((d) => d.sessionId.equals(sessionId))).getSingleOrNull();
    final attached = _attached[sessionId];
    final (aside, attachedAside) = (row?.aside, attached?.aside);
    return ChatDraft(
      text: row?.content ?? '',
      images: attached?.images ?? const [],
      files: attached?.files ?? const [],
      aside: aside == null && attachedAside == null
          ? null
          : ChatDraft(
              text: aside ?? '',
              images: attachedAside?.images ?? const [],
              files: attachedAside?.files ?? const [],
            ),
    );
  }

  @override
  void hold(int sessionId, ChatDraft draft) => _held[sessionId] = draft;

  @override
  Future<void> close() async {
    _isClosed = true;
    final held = Map<int, ChatDraft>.of(_held);
    _held.clear();
    for (final MapEntry(key: sessionId, value: draft) in held.entries) {
      await _write(sessionId, draft);
    }
  }

  @override
  Future<void> write(int sessionId, ChatDraft draft) async {
    if (_isClosed) return;
    _held.remove(sessionId);
    await _write(sessionId, draft);
  }

  Future<void> _write(int sessionId, ChatDraft draft) async {
    final aside = draft.aside;
    if (!_hasAttachments(draft) && (aside == null || !_hasAttachments(aside))) {
      _attached.remove(sessionId);
    } else {
      _attached[sessionId] = draft;
      await _forgetDeletedChats();
    }
    final asideText = aside == null || aside.text.trim().isEmpty ? null : aside.text;
    if (draft.text.trim().isEmpty && asideText == null) {
      await (_database.delete(
        _database.chatDraftsTable,
      )..where((d) => d.sessionId.equals(sessionId))).go();
      return;
    }
    await _database.transaction(() async {
      final chat = await (_database.select(
        _database.sessionsTable,
      )..where((s) => s.id.equals(sessionId))).getSingleOrNull();
      if (chat == null) return;
      await _database
          .into(_database.chatDraftsTable)
          .insertOnConflictUpdate(
            ChatDraftsTableCompanion.insert(
              sessionId: Value<int>(sessionId),
              content: draft.text,
              aside: Value<String?>(asideText),
            ),
          );
    });
  }

  static bool _hasAttachments(ChatDraft draft) => draft.images.isNotEmpty || draft.files.isNotEmpty;

  /// Images are large: those of chats that are gone are not kept.
  Future<void> _forgetDeletedChats() async {
    final sessions = _database.sessionsTable;
    final chats =
        await (_database.selectOnly(sessions)
              ..addColumns(<Expression<Object>>[sessions.id])
              ..where(sessions.id.isIn(_attached.keys)))
            .map((row) => row.read(sessions.id))
            .get();
    _attached.removeWhere((sessionId, _) => !chats.contains(sessionId));
  }
}
