import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/acp/session_problem.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/prompt_sending/models/slash_command.dart';
import 'package:flutter_code_agent/session_config/models/config_option.dart';
import 'package:meta/meta.dart';

/// {@template chat_runtime}
/// One chat as the chat feature reads it: its journal and its live state.
///
/// Every field but [events] is a snapshot of the moment the value was made. [events] is a
/// read-only view of the journal, which keeps growing: it also shows the events added after this
/// value was made.
/// {@endtemplate}
@immutable
final class ChatRuntime {
  /// {@macro chat_runtime}
  const ChatRuntime({
    required this.sessionId,
    required this.agentId,
    required this.events,
    required this.openPermissionIds,
    required this.status,
    required this.problem,
    required this.canForceStop,
    required this.canRetryPrompt,
    required this.configOptions,
    required this.bypassBlocked,
    required this.preparingTurn,
    required this.commands,
    required this.canSteer,
    required this.suggestion,
  });

  /// `sessions.id`.
  final int sessionId;

  /// Agent that runs the chat.
  final String agentId;

  /// The journal's visible events in `seq` order: a live, read-only view of the growing journal,
  /// not a snapshot like the other fields, so it shows later events too; read it when the feed is
  /// folded.
  final List<SessionEvent> events;

  /// Permission request ids still open in this run.
  final Set<String> openPermissionIds;

  /// Session status.
  final SessionStatus status;

  /// Why the session cannot continue, if it cannot.
  final SessionProblem? problem;

  /// Stop hangs; the agent can be force-stopped.
  final bool canForceStop;

  /// The last prompt can be repeated after a login.
  final bool canRetryPrompt;

  /// Agent settings (mode, model, …), once the agent session exists.
  final List<ConfigOption> configOptions;

  /// The mode is `bypassPermissions` and the user has not allowed it for this chat.
  final bool bypassBlocked;

  /// The turn's prompt is not sent yet.
  final bool preparingTurn;

  /// Slash commands of the agent.
  final List<SlashCommand> commands;

  /// The agent takes messages into a running turn.
  final bool canSteer;

  /// The next message as the agent suggests it; `null` without one.
  final String? suggestion;
}
