import 'package:control/control.dart';
import 'package:flutter_code_agent/project_copy_deletion/data/project_copy_deletion_repository.dart';
import 'package:flutter_code_agent/project_copy_deletion/models/copy_contents.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'project_copy_deletion_controller.freezed.dart';

@freezed
sealed class ProjectCopyDeletionState with _$ProjectCopyDeletionState {
  /// The copies are being looked at.
  const factory ProjectCopyDeletionState.initial() = ProjectCopyDeletion$InitialState;

  /// What is in the [copies]. [hasChanged] tells that it is not what the user agreed to a moment
  /// ago, [error] why they were not deleted.
  const factory ProjectCopyDeletionState.seen(
    Map<int, CopyContents> copies, {
    @Default(false) bool hasChanged,
    Object? error,
  }) = ProjectCopyDeletion$SeenState;

  const factory ProjectCopyDeletionState.inProgress(Map<int, CopyContents> copies) =
      ProjectCopyDeletion$InProgressState;

  /// The copies could not be looked at.
  const factory ProjectCopyDeletionState.error({Object? error}) = ProjectCopyDeletion$ErrorState;

  const factory ProjectCopyDeletionState.completed() = ProjectCopyDeletion$CompletedState;
}

/// Looks at the copy [projectId], or at all copies of the project [projectId], and deletes them.
final class ProjectCopyDeletionController extends StateController<ProjectCopyDeletionState>
    with DroppableControllerHandler {
  /// Creates the controller.
  ProjectCopyDeletionController({
    required this._repository,
    required this.projectId,
    super.initialState = const ProjectCopyDeletionState.initial(),
  });

  final IProjectCopyDeletionRepository _repository;

  /// `projects.id` of the copy or of the project.
  final int projectId;

  /// Reads what is in the copies.
  void look() => handle(
    () async => setState(ProjectCopyDeletionState.seen(await _repository.look(projectId))),
    error: (error, stackTrace) async => setState(ProjectCopyDeletionState.error(error: error)),
  );

  /// Deletes what was seen last.
  void delete() {
    if (state case ProjectCopyDeletion$SeenState(:final copies)) {
      handle(
        () async {
          setState(ProjectCopyDeletionState.inProgress(copies));
          try {
            await _repository.delete(projectId, copies);
          } on CopyChangedException {
            setState(
              ProjectCopyDeletionState.seen(await _repository.look(projectId), hasChanged: true),
            );
            return;
          }
          setState(const ProjectCopyDeletionState.completed());
        },
        error: (error, stackTrace) async =>
            setState(ProjectCopyDeletionState.seen(copies, error: error)),
      );
    }
  }
}
