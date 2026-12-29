import 'package:flutter_code_agent/project_copy/data/project_copy_repository.dart';

/// Copies for tests: [makes] says how a chat's copy ends, [calls] what was asked for.
final class MemoryProjectCopyRepository implements IProjectCopyRepository {
  /// The copy of each chat; one that is missing here is made at once.
  final Map<int, Future<MadeCopy> Function()> makes = <int, Future<MadeCopy> Function()>{};

  /// `make 1`, `leave 1`, `name 10 Fix it`.
  final List<String> calls = <String>[];

  /// Thrown by [nameBranch].
  Exception? nameError;

  /// Runs in place of [leave].
  Future<void> Function(int sessionId)? onLeave;

  @override
  Future<MadeCopy> make(int sessionId) {
    calls.add('make $sessionId');
    return makes[sessionId]?.call() ??
        Future<MadeCopy>.value((projectId: 100 + sessionId, warning: null));
  }

  @override
  Future<void> leave(int sessionId) async {
    calls.add('leave $sessionId');
    await onLeave?.call(sessionId);
  }

  @override
  Future<void> nameBranch(int projectId, String message) async {
    calls.add('name $projectId $message');
    if (nameError case final error?) throw error;
  }
}
