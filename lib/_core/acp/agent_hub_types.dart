import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/utils/expected_exception.dart';
import 'package:meta/meta.dart';

/// Starts an agent; replaced in tests.
typedef AgentConnector = Future<AgentConnection> Function(
  AgentDefinition definition,
  AgentPermissionHandler onPermission,
);

/// Hooks around every turn (the changed-files snapshot uses it).
abstract interface class TurnObserver {
  /// Runs before `session/prompt` is sent; the turn waits for it.
  Future<Object?> beforeTurn(LiveSession session);

  /// Runs after the turn; a non-null result is journaled as a durable
  /// [SessionEventKind.turnFiles] event.
  Future<Map<String, Object?>?> afterTurn(LiveSession session, Object? beforeToken);
}

/// A chat went from one status to another.
typedef SessionStatusChange = ({int sessionId, SessionStatus from, SessionStatus to});

/// A message for the UI that is not part of any journal (for example a
/// journal write that failed).
final class HubNotice {
  /// Creates a notice.
  const HubNotice(this.sessionId, this.message);

  /// App session it belongs to.
  final int sessionId;

  /// What happened.
  final String message;
}

/// JSON-RPC error code of `authRequired`.
const int kAcpAuthRequiredCode = -32000;

/// JSON-RPC error code of "resource not found" (unknown session on load).
const int kAcpResourceNotFoundCode = -32002;

/// A chat of an agent that is no longer configured cannot start (its problem
/// is [SessionProblemKind.removed]).
final class AgentRemovedException implements Exception {
  /// Creates the exception.
  const AgentRemovedException();

  @override
  String toString() => 'AgentRemovedException: This agent was removed';
}

/// A prompt was not sent: the chat's mode is `bypassPermissions` and the user
/// has not allowed it ([AgentHub.acknowledgeBypass]). The prompt can be
/// repeated afterwards.
final class BypassNotAllowedException extends ExpectedException {
  /// Creates the exception.
  const BypassNotAllowedException();

  @override
  String toString() => 'BypassNotAllowedException: bypassPermissions is not allowed for this chat';
}

/// A chat was left as it is: its agent works in it ([AgentHub.fork]).
final class AgentBusyException extends ExpectedException {
  /// Creates the exception.
  const AgentBusyException();

  @override
  String toString() => 'AgentBusyException: the agent works in this chat';
}

/// The agent does not copy sessions ([AgentHub.fork]).
final class ForkNotSupportedException extends ExpectedException {
  /// Creates the exception.
  const ForkNotSupportedException();

  @override
  String toString() => 'ForkNotSupportedException: this agent cannot fork a chat';
}

/// {@template agent_session}
/// A session an agent keeps, from this app or from a terminal ([AgentHub.agentSessions]).
/// {@endtemplate}
@immutable
final class AgentSession {
  /// {@macro agent_session}
  const AgentSession({required this.id, this.title = '', this.updatedAt});

  /// The id the agent gave it.
  final String id;

  /// What it is about; may be empty.
  final String title;

  /// When something was last said in it.
  final DateTime? updatedAt;
}

/// The files of a project were left alone: an agent works there ([AgentHub.whileIdle]).
final class FilesInUseException extends ExpectedException {
  /// Creates the exception.
  const FilesInUseException();

  @override
  String toString() => 'FilesInUseException: an agent works in this project';
}
