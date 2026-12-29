import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/project_copy_merge/data/project_copy_merge_repository.dart';
import 'package:flutter_code_agent/project_copy_merge/models/copy_merge.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'project_copy_merge_controller.freezed.dart';

@freezed
sealed class ProjectCopyMergeState with _$ProjectCopyMergeState {
  /// Nothing is known yet.
  const factory ProjectCopyMergeState.initial() = ProjectCopyMerge$InitialState;

  /// What a merge would do. [hasMoved] tells that it is not what the user agreed to a moment ago,
  /// [error] why the merge did not go through.
  const factory ProjectCopyMergeState.seen(
    CopyMerge merge, {
    @Default(false) bool hasMoved,
    Object? error,
  }) = ProjectCopyMerge$SeenState;

  const factory ProjectCopyMergeState.inProgress(CopyMerge merge) =
      ProjectCopyMerge$InProgressState;

  /// Git could not tell what a merge would do.
  const factory ProjectCopyMergeState.error({Object? error}) = ProjectCopyMerge$ErrorState;

  const factory ProjectCopyMergeState.completed(CopyMerge merge) = ProjectCopyMerge$CompletedState;
}

/// Looks at what the copy [copyId] would bring into its project, and merges it.
final class ProjectCopyMergeController extends StateController<ProjectCopyMergeState>
    with SequentialControllerHandler {
  /// Creates the controller.
  ProjectCopyMergeController({
    required this._repository,
    required this.copyId,
    super.initialState = const ProjectCopyMergeState.initial(),
  });

  final IProjectCopyMergeRepository _repository;

  /// `projects.id` of the copy.
  final int copyId;

  /// Counts the looks: only the last one asked for is worth running git for.
  int _latest = 0;
  Completer<void>? _cancel;

  /// Reads both sides again. What is known stays until then.
  void look() {
    final id = ++_latest;
    handle(
      () async {
        if (id != _latest) return;
        final merge = await _repository.look(copyId);
        if (id == _latest) setState(ProjectCopyMergeState.seen(merge));
      },
      error: (error, stackTrace) async {
        if (id == _latest) setState(ProjectCopyMergeState.error(error: error));
      },
    ).ignore();
  }

  /// Merges what was seen last, if nothing is in the way of it.
  void merge() {
    if (state case ProjectCopyMerge$SeenState(:final merge) when merge.isReady) {
      _latest++;
      final cancel = _cancel = Completer<void>();
      setState(ProjectCopyMergeState.inProgress(merge));
      handle(
        () async {
          try {
            await _repository.merge(copyId, merge, cancelled: cancel.future);
            setState(ProjectCopyMergeState.completed(merge));
          } on BranchMovedException {
            setState(ProjectCopyMergeState.seen(await _repository.look(copyId), hasMoved: true));
          } on GitCancelledException {
            setState(ProjectCopyMergeState.seen(merge));
          }
        },
        error: (error, stackTrace) async =>
            setState(ProjectCopyMergeState.seen(merge, error: error)),
      ).ignore();
    }
  }

  /// Stops the running merge.
  void cancel() {
    if (_cancel case final cancel? when !cancel.isCompleted) cancel.complete();
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}
