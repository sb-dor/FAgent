import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:meta/meta.dart';

/// {@template project}
/// A folder opened in the app, or a copy of one (a git worktree) that chats work in.
/// {@endtemplate}
@immutable
class Project {
  /// {@macro project}
  const Project({
    required this.id,
    required this.path,
    required this.name,
    required this.isFlutter,
    this.trustedAt,
    this.rulesOffered = false,
    this.parentId,
    this.branch,
    this.baseCommit,
  });

  /// Maps a database row. A copy has the trust and the rules offer of its [parent].
  factory Project.fromRow(ProjectRow row, {ProjectRow? parent}) => Project(
    id: row.id,
    path: row.path,
    name: row.name,
    isFlutter: row.isFlutter,
    trustedAt: (parent ?? row).trustedAt,
    rulesOffered: (parent ?? row).rulesOffered,
    parentId: row.parentId,
    branch: row.branch,
    baseCommit: row.baseCommit,
  );

  /// `projects.id`.
  final int id;

  /// Absolute folder path.
  final String path;

  /// Folder name shown in the sidebar.
  final String name;

  /// Has a `pubspec.yaml` depending on `flutter`.
  final bool isFlutter;

  /// When the user allowed agents to run the folder's settings and hooks.
  final DateTime? trustedAt;

  /// Whether the app already offered to write its rules into the project's `docs/rules`.
  final bool rulesOffered;

  /// The project this is a copy of; `null` for a project.
  final int? parentId;

  /// The branch of a copy.
  final String? branch;

  /// The commit a copy started from.
  final String? baseCommit;

  /// Whether this is a copy of a project.
  bool get isCopy => parentId != null;

  /// The project whose skills, MCP servers, trust and rules offer count here.
  int get settingsId => parentId ?? id;

  /// Whether agent sessions may start here.
  bool get isTrusted => trustedAt != null;

  @override
  bool operator ==(Object other) =>
      other is Project &&
      other.id == id &&
      other.path == path &&
      other.name == name &&
      other.isFlutter == isFlutter &&
      other.trustedAt == trustedAt &&
      other.rulesOffered == rulesOffered &&
      other.parentId == parentId &&
      other.branch == branch &&
      other.baseCommit == baseCommit;

  @override
  int get hashCode => Object.hash(
    id,
    path,
    name,
    isFlutter,
    trustedAt,
    rulesOffered,
    parentId,
    branch,
    baseCommit,
  );
}
