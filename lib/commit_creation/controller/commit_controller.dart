import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/commit_creation/data/commit_repository.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'commit_controller.freezed.dart';

@freezed
sealed class CommitState with _$CommitState {
  const factory CommitState.initial() = Commit$InitialState;

  const factory CommitState.inProgress() = Commit$InProgressState;

  const factory CommitState.error({Object? error}) = Commit$ErrorState;

  /// The commit with the short [hash] is made.
  const factory CommitState.completed(String hash) = Commit$CompletedState;
}

/// Commits the files the user chose.
final class CommitController extends StateController<CommitState> with DroppableControllerHandler {
  /// Creates the controller.
  CommitController({required this._repository, super.initialState = const CommitState.initial()});

  final ICommitRepository _repository;
  Completer<void>? _cancel;

  /// Commits [files] of the repository [root] with [message].
  void commit(
    String root, {
    required int projectId,
    required List<GitFile> files,
    required String message,
  }) => handle(
    () async {
      final cancel = _cancel = Completer<void>();
      setState(const CommitState.inProgress());
      final hash = await _repository.commit(
        root,
        projectId: projectId,
        files: files,
        message: message,
        cancelled: cancel.future,
      );
      setState(CommitState.completed(hash));
    },
    error: (error, stackTrace) async => setState(
      error is GitCancelledException
          ? const CommitState.initial()
          : CommitState.error(error: error),
    ),
  );

  /// Stops the running commit, with the hooks it waits for.
  void cancel() {
    if (_cancel case final cancel? when !cancel.isCompleted) cancel.complete();
  }

  /// Takes the message about the last commit away.
  void reset() {
    if (state is! Commit$InProgressState) setState(const CommitState.initial());
  }
}
