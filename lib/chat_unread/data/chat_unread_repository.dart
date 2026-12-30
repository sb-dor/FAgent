import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/notifications/system_notifications.dart';
import 'package:flutter_code_agent/_core/utils/follow_stream.dart';

/// Which chats have news the user has not seen.
abstract interface class IChatUnreadRepository {
  /// Status changes of every chat. Ends with the agents or when the subscription is cancelled.
  Stream<SessionStatusChange> statusChanges();

  /// The chat in the sidebar that chat [sessionId] belongs to: itself, or the one a side chat is
  /// beside. `null` when it was deleted.
  Future<int?> chatOf(int sessionId);

  /// How many chats of the sidebar have news, now and after every change.
  Stream<int> unreadCount();

  /// Shows [count] on the icon of the app in the Dock; nothing for 0.
  Future<void> setBadge(int count);

  /// Says that chat [sessionId] has news, or that the user has seen them.
  Future<void> setUnread(int sessionId, {required bool isUnread});
}

/// [IChatUnreadRepository] over the database.
final class ChatUnreadRepositoryImpl implements IChatUnreadRepository {
  /// Creates the repository; [statusChanges] are those of the agent hub.
  ChatUnreadRepositoryImpl({
    required this._database,
    required Stream<SessionStatusChange> statusChanges,
    required this._notifications,
  }) : _changes = statusChanges;

  final AppDatabase _database;
  final Stream<SessionStatusChange> _changes;
  final ISystemNotifications _notifications;

  @override
  Stream<SessionStatusChange> statusChanges() => followStream(_changes);

  @override
  Future<int?> chatOf(int sessionId) async {
    final chat = await (_database.select(
      _database.sessionsTable,
    )..where((s) => s.id.equals(sessionId))).getSingleOrNull();
    return chat == null ? null : chat.sideOf ?? chat.id;
  }

  @override
  Stream<int> unreadCount() {
    final sessions = _database.sessionsTable;
    final count = sessions.id.count();
    return (_database.selectOnly(sessions)
          ..addColumns(<Expression<Object>>[count])
          ..where(sessions.unreadAt.isNotNull() & sessions.archivedAt.isNull()))
        .watchSingle()
        .map((row) => row.read(count) ?? 0)
        .distinct();
  }

  @override
  Future<void> setBadge(int count) => _notifications.setBadge(count);

  @override
  Future<void> setUnread(int sessionId, {required bool isUnread}) =>
      // Only a change is written: every write makes the sidebar read the chats again.
      (_database.update(_database.sessionsTable)..where(
            (s) =>
                s.id.equals(sessionId) & (isUnread ? s.unreadAt.isNull() : s.unreadAt.isNotNull()),
          ))
          .write(SessionsTableCompanion(unreadAt: Value(isUnread ? DateTime.now() : null)));
}
