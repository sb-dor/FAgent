import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/change_comments/data/agent_comments_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'agent_comments_controller.freezed.dart';

@freezed
sealed class AgentCommentsState with _$AgentCommentsState {
  const factory AgentCommentsState.initial() = AgentComments$InitialState;

  /// [comment] was just left; [count] tells repeated equal ones apart.
  const factory AgentCommentsState.completed({required AgentComment comment, required int count}) =
      AgentComments$CompletedState;
}

/// The latest comment an agent left on a change.
final class AgentCommentsController extends StateController<AgentCommentsState>
    with SequentialControllerHandler {
  AgentCommentsController({
    required this._repository,
    super.initialState = const AgentCommentsState.initial(),
  });

  final IAgentCommentsRepository _repository;
  StreamSubscription<AgentComment>? _subscription;
  var _count = 0;

  /// Starts listening.
  void watch() => handle(() async {
    await _subscription?.cancel();
    _subscription = _repository.comments().listen(
      (comment) => setState(AgentCommentsState.completed(comment: comment, count: ++_count)),
    );
  });

  @override
  void dispose() {
    _subscription?.cancel().ignore();
    super.dispose();
  }
}
