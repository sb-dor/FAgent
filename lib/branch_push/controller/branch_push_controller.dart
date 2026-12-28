import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/branch_push/data/branch_push_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'branch_push_controller.freezed.dart';

@freezed
sealed class BranchPushState with _$BranchPushState {
  const factory BranchPushState.initial() = BranchPush$InitialState;

  const factory BranchPushState.inProgress() = BranchPush$InProgressState;

  const factory BranchPushState.error({Object? error}) = BranchPush$ErrorState;

  const factory BranchPushState.completed() = BranchPush$CompletedState;
}

/// Pushes a branch.
final class BranchPushController extends StateController<BranchPushState>
    with DroppableControllerHandler {
  /// Creates the controller.
  BranchPushController({
    required this._repository,
    super.initialState = const BranchPushState.initial(),
  });

  final IBranchPushRepository _repository;
  Completer<void>? _cancel;

  /// Pushes [branch] of the repository [root], up to [head], to [remote].
  void push(String root, {required String remote, required String branch, required String head}) =>
      handle(
        () async {
          final cancel = _cancel = Completer<void>();
          setState(const BranchPushState.inProgress());
          await _repository.push(
            root,
            remote: remote,
            branch: branch,
            head: head,
            cancelled: cancel.future,
          );
          setState(const BranchPushState.completed());
        },
        error: (error, stackTrace) async => setState(
          error is GitCancelledException
              ? const BranchPushState.initial()
              : BranchPushState.error(error: error),
        ),
      );

  /// Stops the running push.
  void cancel() {
    if (_cancel case final cancel? when !cancel.isCompleted) cancel.complete();
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}
