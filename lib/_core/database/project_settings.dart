import 'package:flutter_code_agent/_core/database/database.dart';

/// The project whose skills, MCP servers, trust and rules offer count for project [projectId]: the
/// one it is a copy of, or itself.
Future<int> settingsProjectId(AppDatabase database, int projectId) async =>
    (await (database.select(
      database.projectsTable,
    )..where((project) => project.id.equals(projectId))).getSingleOrNull())?.parentId ??
    projectId;
