import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/pull_request/data/pull_request_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'pull_request_controller.freezed.dart';

@freezed
sealed class PullRequestState with _$PullRequestState {
  const factory PullRequestState.initial() = PullRequest$InitialState;

  const factory PullRequestState.inProgress() = PullRequest$InProgressState;

  const factory PullRequestState.error({Object? error}) = PullRequest$ErrorState;

  /// [page] is the pull request, or where the user creates it.
  const factory PullRequestState.completed(Uri page) = PullRequest$CompletedState;
}

/// Pushes a branch and creates its pull request.
final class PullRequestController extends StateController<PullRequestState>
    with DroppableControllerHandler {
  /// Creates the controller.
  PullRequestController({
    required this._repository,
    super.initialState = const PullRequestState.initial(),
  });

  final IPullRequestRepository _repository;
  Completer<void>? _cancel;

  /// See [IPullRequestRepository.open].
  void open(
    GitChanges changes, {
    required String base,
    required String title,
    required String body,
    required bool withCli,
    String? newBranch,
  }) => handle(
    () async {
      final cancel = _cancel = Completer<void>();
      setState(const PullRequestState.inProgress());
      final page = await _repository.open(
        changes,
        base: base,
        title: title,
        body: body,
        withCli: withCli,
        newBranch: newBranch,
        cancelled: cancel.future,
      );
      setState(PullRequestState.completed(page));
    },
    error: (error, stackTrace) async => setState(
      error is GitCancelledException
          ? const PullRequestState.initial()
          : PullRequestState.error(error: error),
    ),
  );

  /// Stops what runs.
  void cancel() {
    if (_cancel case final cancel? when !cancel.isCompleted) cancel.complete();
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}
