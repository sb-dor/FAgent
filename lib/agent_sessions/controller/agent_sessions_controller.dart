import 'package:control/control.dart';
import 'package:flutter_code_agent/agent_sessions/data/agent_sessions_repository.dart';
import 'package:flutter_code_agent/agent_sessions/models/agent_session_list.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'agent_sessions_controller.freezed.dart';

@freezed
sealed class AgentSessionsState with _$AgentSessionsState {
  const factory AgentSessionsState.initial() = AgentSessions$InitialState;

  /// The agents are asked.
  const factory AgentSessionsState.inProgress() = AgentSessions$InProgressState;

  const factory AgentSessionsState.error({Object? error}) = AgentSessions$ErrorState;

  /// What the agents answered.
  const factory AgentSessionsState.completed(AgentSessionList list) = AgentSessions$CompletedState;
}

/// Asks the agents for the sessions they keep for a project.
final class AgentSessionsController extends StateController<AgentSessionsState>
    with SequentialControllerHandler {
  /// Creates the controller.
  AgentSessionsController({
    required this._repository,
    super.initialState = const AgentSessionsState.initial(),
  });

  final IAgentSessionsRepository _repository;

  /// Asks the agents [agentIds] about project [projectId].
  void load(int projectId, List<String> agentIds) => handle(() async {
    setState(const AgentSessionsState.inProgress());
    setState(AgentSessionsState.completed(await _repository.sessions(projectId, agentIds)));
  }, error: (error, _) async => setState(AgentSessionsState.error(error: error)));
}
