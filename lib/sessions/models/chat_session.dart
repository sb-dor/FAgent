import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:meta/meta.dart';

/// {@template chat_session}
/// A chat in the sidebar.
/// {@endtemplate}
@immutable
class ChatSession {
  /// {@macro chat_session}
  const ChatSession({
    required this.id,
    required this.projectId,
    required this.agentId,
    required this.title,
    required this.updatedAt,
    this.agentSessionId,
    this.isArchived = false,
    this.isUnread = false,
    this.pinnedAt,
  });

  /// Maps a database row.
  factory ChatSession.fromRow(SessionRow row) => ChatSession(
    id: row.id,
    projectId: row.projectId,
    agentId: row.agentId,
    title: row.title,
    updatedAt: row.updatedAt,
    agentSessionId: row.acpSessionId,
    isArchived: row.archivedAt != null,
    isUnread: row.unreadAt != null,
    pinnedAt: row.pinnedAt,
  );

  /// `sessions.id`.
  final int id;

  /// Project the chat belongs to.
  final int projectId;

  /// Agent that runs the chat.
  final String agentId;

  /// First words of the first prompt; empty for a new chat.
  final String title;

  /// Last activity.
  final DateTime updatedAt;

  /// The agent's own id of the chat; `null` until the first message is sent.
  final String? agentSessionId;

  /// The agent has the chat: its first message was sent.
  bool get hasAgentSession => agentSessionId != null;

  /// The user put the chat away: the sidebar shows it only when asked.
  final bool isArchived;

  /// The chat has news the user has not seen, or the user marked it to come back to.
  final bool isUnread;

  /// When the user pinned the chat above the others of its project; `null` for one that is not.
  final DateTime? pinnedAt;

  @override
  bool operator ==(Object other) =>
      other is ChatSession &&
      other.id == id &&
      other.projectId == projectId &&
      other.agentId == agentId &&
      other.title == title &&
      other.updatedAt == updatedAt &&
      other.agentSessionId == agentSessionId &&
      other.isArchived == isArchived &&
      other.isUnread == isUnread &&
      other.pinnedAt == pinnedAt;

  @override
  int get hashCode => Object.hash(
    id,
    projectId,
    agentId,
    title,
    updatedAt,
    agentSessionId,
    isArchived,
    isUnread,
    pinnedAt,
  );
}
