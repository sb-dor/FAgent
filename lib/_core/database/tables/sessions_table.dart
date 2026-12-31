import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/database/tables/projects_table.dart';

/// Chats with an agent inside a project.
@DataClassName('SessionRow')
class SessionsTable extends Table {
  @override
  String? get tableName => 'sessions';

  IntColumn get id => integer().autoIncrement()();

  IntColumn get projectId =>
      integer().references(ProjectsTable, #id, onDelete: KeyAction.cascade)();

  /// `AgentDefinition.id` of the agent that runs this chat.
  TextColumn get agentId => text()();

  /// ACP session id; `null` until the first prompt creates the agent session.
  TextColumn get acpSessionId => text().nullable()();

  /// First 60 characters of the first prompt, then the name the agent gives the chat, unless the
  /// user gave it one.
  TextColumn get title => text().withDefault(const Constant(''))();

  /// When the user gave the chat its [title], which the agent then does not change; `null` for a
  /// chat they did not name.
  DateTimeColumn get namedAt => dateTime().nullable()();

  /// When the user allowed `bypassPermissions` for this chat; `null` until
  /// then (a chat in that mode does not accept prompts).
  DateTimeColumn get bypassAllowedAt => dateTime().nullable()();

  /// When the user put the chat away; `null` for one in the sidebar.
  DateTimeColumn get archivedAt => dateTime().nullable()();

  /// Since when the chat has news the user has not seen; `null` for one without.
  DateTimeColumn get unreadAt => dateTime().nullable()();

  /// When the user pinned the chat above the others of its project; `null` for one that is not.
  DateTimeColumn get pinnedAt => dateTime().nullable()();

  /// The chat a side question is asked beside: this one is a fork of it that no list shows.
  IntColumn get sideOf =>
      integer().nullable().references(SessionsTable, #id, onDelete: KeyAction.cascade)();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
