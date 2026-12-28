import 'package:flutter_code_agent/git_changes/data/git_changes_repository.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';

/// An [IGitChangesRepository] with what a test gives it.
final class MemoryGitChangesRepository implements IGitChangesRepository {
  /// Creates the repository.
  MemoryGitChangesRepository({this.next});

  /// What [changes] returns; without it the folder is not in git.
  GitChanges? next;

  /// Thrown by [changes] while set.
  Exception? error;

  /// [changes] waits for it.
  Future<void>? gate;

  /// The folder of every [changes].
  final List<String> folders = <String>[];

  @override
  Future<GitChanges?> changes(String folder) async {
    folders.add(folder);
    final answer = next;
    await gate;
    if (error case final Exception error) throw error;
    return answer;
  }
}
