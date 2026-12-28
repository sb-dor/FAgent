import 'package:control/control.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/pull_request/data/pull_request_repository.dart';
import 'package:flutter_code_agent/pull_request/models/pull_request_draft.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'pull_request_draft_controller.freezed.dart';

@freezed
sealed class PullRequestDraftState with _$PullRequestDraftState {
  const factory PullRequestDraftState.inProgress() = PullRequestDraft$InProgressState;

  const factory PullRequestDraftState.error({Object? error}) = PullRequestDraft$ErrorState;

  const factory PullRequestDraftState.completed(PullRequestDraft draft) =
      PullRequestDraft$CompletedState;
}

/// Prepares what a pull request starts with.
final class PullRequestDraftController extends StateController<PullRequestDraftState>
    with SequentialControllerHandler {
  /// Creates the controller.
  PullRequestDraftController({
    required this._repository,
    super.initialState = const PullRequestDraftState.inProgress(),
  });

  final IPullRequestRepository _repository;

  /// Reads the commits of [changes].
  void load(GitChanges changes) => handle(() async {
    setState(const PullRequestDraftState.inProgress());
    setState(PullRequestDraftState.completed(await _repository.prepare(changes)));
  }, error: (error, stackTrace) async => setState(PullRequestDraftState.error(error: error)));
}
