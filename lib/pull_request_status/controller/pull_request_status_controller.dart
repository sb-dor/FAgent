import 'package:control/control.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/pull_request_status/data/pull_request_status_repository.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:l/l.dart';

part 'pull_request_status_controller.freezed.dart';

@freezed
sealed class PullRequestStatusState with _$PullRequestStatusState {
  const factory PullRequestStatusState.initial() = PullRequestStatus$InitialState;

  /// The pull request of [branch] in the repository [root]; `null` without one.
  const factory PullRequestStatusState.completed({
    required String root,
    required String? branch,
    PullRequestStatus? status,
  }) = PullRequestStatus$CompletedState;
}

/// Keeps the pull request of the branch of the selected project.
final class PullRequestStatusController extends StateController<PullRequestStatusState>
    with SequentialControllerHandler {
  /// Creates the controller.
  PullRequestStatusController({
    required this._repository,
    super.initialState = const PullRequestStatusState.initial(),
  });

  final IPullRequestStatusRepository _repository;

  /// Counts the loads: only the last one asked for is worth a request.
  int _latest = 0;

  /// Asks for the pull request of the branch of [changes]. What is known about it stays until then,
  /// and also when the answer does not come; what is known about another branch does not.
  void load(GitChanges changes) {
    final id = ++_latest;
    final GitChanges(:root, :branch) = changes;
    final isKnown = switch (state) {
      PullRequestStatus$CompletedState(root: final knownRoot, branch: final knownBranch) =>
        knownRoot == root && knownBranch == branch,
      _ => false,
    };
    if (!isKnown) _show(const PullRequestStatusState.initial());
    handle(
      () async {
        if (id != _latest) return;
        final status = await _repository.find(changes);
        if (id != _latest) return;
        _show(PullRequestStatusState.completed(root: root, branch: branch, status: status));
      },
      // Without a network the app works as before: the user did not ask for this.
      error: (error, stackTrace) async =>
          l.w('PullRequestStatus | could not ask for the pull request: $error', stackTrace),
    ).ignore();
  }

  /// Forgets the pull request: no repository is selected.
  void clear() {
    _latest++;
    _show(const PullRequestStatusState.initial());
  }

  void _show(PullRequestStatusState next) {
    if (next != state) setState(next);
  }

  /// The pull request, once it is known.
  PullRequestStatus? get status => switch (state) {
    PullRequestStatus$CompletedState(:final status) => status,
    _ => null,
  };
}
