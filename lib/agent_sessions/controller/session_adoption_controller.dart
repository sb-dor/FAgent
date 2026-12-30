import 'package:control/control.dart';
import 'package:flutter_code_agent/agent_sessions/data/agent_sessions_repository.dart';
import 'package:flutter_code_agent/agent_sessions/models/agent_session_list.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'session_adoption_controller.freezed.dart';

@freezed
sealed class SessionAdoptionState with _$SessionAdoptionState {
  const factory SessionAdoptionState.initial() = SessionAdoption$InitialState;

  /// The agent opens [session].
  const factory SessionAdoptionState.inProgress(ListedSession session) =
      SessionAdoption$InProgressState;

  /// It did not open, and there is no new chat.
  const factory SessionAdoptionState.error({Object? error}) = SessionAdoption$ErrorState;

  /// Chat [sessionId] goes on with it.
  const factory SessionAdoptionState.completed(int sessionId) = SessionAdoption$CompletedState;
}

/// Makes a chat of a session an agent keeps; a second request while one runs is dropped.
final class SessionAdoptionController extends StateController<SessionAdoptionState>
    with DroppableControllerHandler {
  /// Creates the controller.
  SessionAdoptionController({
    required this._repository,
    super.initialState = const SessionAdoptionState.initial(),
  });

  final IAgentSessionsRepository _repository;

  /// Makes a chat of [session] in project [projectId].
  void adopt(int projectId, ListedSession session) => handle(() async {
    setState(SessionAdoptionState.inProgress(session));
    setState(SessionAdoptionState.completed(await _repository.adopt(projectId, session)));
  }, error: (error, _) async => setState(SessionAdoptionState.error(error: error)));
}
