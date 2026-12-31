import 'package:drift/drift.dart';
import 'package:flutter_code_agent/_core/database/tables/sessions_table.dart';

/// What the user typed in a chat and has not sent. There is no row for an empty message field with nothing put aside;
/// deleting the chat deletes its row.
@DataClassName('ChatDraftRow')
class ChatDraftsTable extends Table {
  @override
  String? get tableName => 'chat_drafts';

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{sessionId};

  IntColumn get sessionId =>
      integer().references(SessionsTable, #id, onDelete: KeyAction.cascade)();

  TextColumn get content => text()();

  /// The text the user put aside to send something else first.
  TextColumn get aside => text().nullable()();
}
