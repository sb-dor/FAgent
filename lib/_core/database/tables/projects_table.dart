import 'package:drift/drift.dart';

/// Flutter projects opened in the app (the sidebar list), and the copies of them chats work in.
@DataClassName('ProjectRow')
class ProjectsTable extends Table {
  @override
  String? get tableName => 'projects';

  IntColumn get id => integer().autoIncrement()();

  /// Absolute path to the project folder.
  TextColumn get path => text().unique()();

  TextColumn get name => text()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  DateTimeColumn get lastOpenedAt => dateTime().nullable()();

  /// The folder has a `pubspec.yaml` depending on `flutter`. Re-checked when
  /// the project is opened.
  BoolColumn get isFlutter => boolean().withDefault(const Constant(false))();

  /// When the user allowed agents to run this folder's settings and hooks.
  /// No agent session starts in the project while this is `null`.
  DateTimeColumn get trustedAt => dateTime().nullable()();

  /// Whether the app already offered to write its rules into the project's `docs/rules` (the
  /// user added them, declined, or the app created the project with them).
  BoolColumn get rulesOffered => boolean().withDefault(const Constant(false))();

  /// The project this row is a copy of (a git worktree); `null` for a project.
  IntColumn get parentId =>
      integer().nullable().references(ProjectsTable, #id, onDelete: KeyAction.cascade)();

  /// The branch of a copy.
  TextColumn get branch => text().nullable()();

  /// The commit a copy started from.
  TextColumn get baseCommit => text().nullable()();
}
