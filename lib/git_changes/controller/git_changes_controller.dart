import 'package:control/control.dart';
import 'package:flutter_code_agent/git_changes/data/git_changes_repository.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'git_changes_controller.freezed.dart';

@freezed
sealed class GitChangesState with _$GitChangesState {
  const factory GitChangesState.initial() = GitChanges$InitialState;

  /// [changes] of the repository around [folder]; `null` outside git.
  const factory GitChangesState.completed(String folder, GitChanges? changes) =
      GitChanges$CompletedState;

  const factory GitChangesState.error(String folder, {Object? error}) = GitChanges$ErrorState;
}

/// Keeps the state of the repository of the selected project.
final class GitChangesController extends StateController<GitChangesState>
    with SequentialControllerHandler {
  /// Creates the controller.
  GitChangesController({
    required this._repository,
    super.initialState = const GitChangesState.initial(),
  });

  final IGitChangesRepository _repository;

  /// Counts the loads: only the last one asked for is worth running git for.
  int _latest = 0;

  /// Reads the repository around [folder]. What is known about it stays until then; what is known
  /// about another folder does not.
  void load(String folder) {
    final id = ++_latest;
    if (!isFor(folder)) setState(const GitChangesState.initial());
    handle(
      () async {
        if (id != _latest) return;
        final changes = await _repository.changes(folder);
        if (id == _latest) setState(GitChangesState.completed(folder, changes));
      },
      error: (error, stackTrace) async {
        if (id == _latest) setState(GitChangesState.error(folder, error: error));
      },
    ).ignore();
  }

  /// Forgets the repository: no project is selected.
  void clear() {
    _latest++;
    if (state is! GitChanges$InitialState) setState(const GitChangesState.initial());
  }

  /// Whether the state is about [folder].
  bool isFor(String folder) => switch (state) {
    GitChanges$CompletedState(folder: final known) ||
    GitChanges$ErrorState(folder: final known) => known == folder,
    GitChanges$InitialState() => false,
  };

  /// The repository, once it is read.
  GitChanges? get changes => switch (state) {
    GitChanges$CompletedState(:final changes) => changes,
    _ => null,
  };
}
