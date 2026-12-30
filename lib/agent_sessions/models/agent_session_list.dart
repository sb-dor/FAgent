import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:meta/meta.dart';

/// A session and the agent that keeps it.
typedef ListedSession = ({String agentId, AgentSession session});

/// {@template agent_session_list}
/// What the agents answered to the question for their sessions of a folder.
/// {@endtemplate}
@immutable
final class AgentSessionList {
  /// {@macro agent_session_list}
  const AgentSessionList({
    this.sessions = const <ListedSession>[],
    this.failures = const <String, Object>{},
  });

  /// The sessions that are no chat yet, the latest first.
  final List<ListedSession> sessions;

  /// Why an agent did not answer, by its id.
  final Map<String, Object> failures;
}
