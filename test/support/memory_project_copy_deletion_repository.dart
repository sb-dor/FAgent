import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/project_copy_deletion/data/project_copy_deletion_repository.dart';
import 'package:flutter_code_agent/project_copy_deletion/models/copy_contents.dart';

/// Deletes the rows of copies in [database]; [contents] says what is in them.
final class MemoryProjectCopyDeletionRepository implements IProjectCopyDeletionRepository {
  /// Creates the repository.
  MemoryProjectCopyDeletionRepository(this.database);

  /// Where the copies are.
  final AppDatabase database;

  /// What [look] returns for a copy; one that is missing here has nothing of its own.
  final Map<int, CopyContents> contents = <int, CopyContents>{};

  /// Thrown by the next [delete], once.
  Exception? error;

  /// The project or copy of every [delete].
  final List<int> deletions = <int>[];

  Future<List<int>> _copies(int projectId) async => <int>[
    for (final row in await database.select(database.projectsTable).get())
      if (row.parentId != null && (row.id == projectId || row.parentId == projectId)) row.id,
  ];

  @override
  Future<Map<int, CopyContents>> look(int projectId) async => <int, CopyContents>{
    for (final id in await _copies(projectId))
      id: contents[id] ?? const CopyContents(branch: 'flarness/x', head: 'a', chats: 1),
  };

  @override
  Future<void> delete(int projectId, Map<int, CopyContents> seen) async {
    if (error case final Exception error) {
      this.error = null;
      throw error;
    }
    deletions.add(projectId);
    for (final id in await _copies(projectId)) {
      await (database.delete(database.projectsTable)..where((row) => row.id.equals(id))).go();
    }
  }
}
