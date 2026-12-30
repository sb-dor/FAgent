import 'package:control/control.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/pull_request_status/data/pull_request_status_repository.dart';
import 'package:flutter_code_agent/pull_request_status/models/check_fix_request.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'check_fix_controller.freezed.dart';

@freezed
sealed class CheckFixState with _$CheckFixState {
  const factory CheckFixState.initial() = CheckFix$InitialState;

  /// The log of [check] is being read.
  const factory CheckFixState.inProgress(PullRequestCheck check) = CheckFix$InProgressState;

  /// The [request] for the agent in chat [sessionId].
  const factory CheckFixState.completed({required int sessionId, required String request}) =
      CheckFix$CompletedState;
}

/// Writes the request to fix a failed check.
final class CheckFixController extends StateController<CheckFixState>
    with DroppableControllerHandler {
  /// Creates the controller.
  CheckFixController({
    required this._repository,
    super.initialState = const CheckFixState.initial(),
  });

  final IPullRequestStatusRepository _repository;

  /// Reads the log of [check] of pull request [number] for the agent in chat [sessionId].
  void prepare(
    GitChanges changes,
    PullRequestCheck check, {
    required int number,
    required int sessionId,
  }) => handle(() async {
    setState(CheckFixState.inProgress(check));
    final log = await _repository.failedLog(changes, check);
    setState(
      CheckFixState.completed(
        sessionId: sessionId,
        request: checkFixRequest(check, number: number, log: log),
      ),
    );
  }, error: (error, stackTrace) async => setState(const CheckFixState.initial())).ignore();
}
