import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/plan_limit.dart';
import 'package:flutter_code_agent/_core/acp/replayed_history.dart';
import 'package:flutter_code_agent/_core/acp/session_event_store.dart';
import 'package:flutter_code_agent/_core/acp/session_problem.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';

export 'package:flutter_code_agent/_core/acp/session_problem.dart';

/// Operation that was interrupted and can be repeated.
enum SessionOperation {
  /// Starting the agent process.
  start,

  /// `session/load`.
  load,

  /// `session/new`.
  create,

  /// `session/prompt`.
  prompt,
}

/// {@template live_session}
/// Runtime state of one chat: its journal, status and the agent session.
///
/// Created and owned by `AgentHub`; the UI only listens.
/// {@endtemplate}
final class LiveSession {
  /// {@macro live_session}
  LiveSession({
    required this.id,
    required this.agentId,
    required this.cwd,
    required this.store,
    this.acpSessionId,
  });

  /// `sessions.id`.
  final int id;

  /// Agent that runs the chat.
  final String agentId;

  /// Project folder (`session/new` cwd). Only `AgentHub.moveTo` changes it.
  String cwd;

  /// The chat journal.
  final SessionEventStore store;

  /// ACP session id, once the agent session exists.
  String? acpSessionId;

  /// Current status.
  final ValueNotifier<SessionStatus> status = ValueNotifier<SessionStatus>(SessionStatus.cold);

  /// Why the session is in `setupFailed`, `needsAuth` or `error`, or why Stop hangs.
  final ValueNotifier<SessionProblem?> problem = ValueNotifier<SessionProblem?>(null);

  /// Stop did not end the turn in time; the agent process can be killed.
  final ValueNotifier<bool> canForceStop = ValueNotifier<bool>(false);

  /// The last prompt failed before running (login needed); it can be repeated.
  final ValueNotifier<bool> canRetryPrompt = ValueNotifier<bool>(false);

  /// Raw `configOptions` (mode, model, …) as last reported by the agent.
  final ValueNotifier<List<Map<String, Object?>>> configOptions =
      ValueNotifier<List<Map<String, Object?>>>(const <Map<String, Object?>>[]);

  /// The limits of the user's plan as the agent last reported them in this run.
  List<PlanLimit> planLimits = const <PlanLimit>[];

  /// The user allowed `bypassPermissions` for this chat (stored with the
  /// chat). Until then a chat whose mode is bypass does not accept prompts.
  final ValueNotifier<bool> bypassAcknowledged = ValueNotifier<bool>(false);

  /// The turn is reserved but its prompt is not sent yet (snapshots of the
  /// project are being taken).
  final ValueNotifier<bool> preparingTurn = ValueNotifier<bool>(false);

  /// The agent's permission mode is `bypassPermissions` (e.g. from the user's
  /// Claude settings or a loaded session) and the user has not allowed it in
  /// this run.
  bool get bypassBlocked =>
      !bypassAcknowledged.value &&
      configOptions.value.any((o) => isModeOption(o) && o['currentValue'] == bypassMode);

  /// Permission mode that accepts every permission.
  static const String bypassMode = 'bypassPermissions';

  /// Whether raw config option [option] is the permission mode.
  static bool isModeOption(Map<String, Object?> option) =>
      option['id'] == 'mode' || option['category'] == 'mode';

  /// Raw `availableCommands` (slash commands). Kept in memory only.
  final ValueNotifier<List<Map<String, Object?>>> availableCommands =
      ValueNotifier<List<Map<String, Object?>>>(const <Map<String, Object?>>[]);

  /// The agent takes messages into a running turn (`AgentHub.steer`); known once it runs.
  final ValueNotifier<bool> canSteer = ValueNotifier<bool>(false);

  /// The next message as the agent suggests it after a turn; `null` when it suggests none or has
  /// worked since. Kept in memory only.
  final ValueNotifier<String?> suggestion = ValueNotifier<String?>(null);

  /// Operation to repeat after `setupFailed` or a login.
  SessionOperation? interrupted;

  /// Content of the last prompt, for "repeat after login".
  List<Map<String, Object?>>? lastPrompt;

  /// The agent session was set up with the app's MCP server; only then are
  /// the app's tools allowed without asking.
  bool hasAppServer = false;

  /// The user allowed the tools that act in the running app for this chat. Kept in memory only.
  bool appActionsAllowed = false;

  /// Rules for the first prompt of the agent session this run created (the
  /// first-message channel); cleared once a prompt carrying them is sent.
  String? firstMessageRules;

  /// While `session/load` replays history, frames are not journaled.
  bool replaying = false;

  /// Collects those frames instead, for a chat that takes over a session of the agent.
  List<ReplayedFrame>? replayed;

  /// End of the running turn, if any.
  Future<void>? turn;

  /// Offers force-stop when Stop takes too long; cancelled when the turn ends.
  Timer? cancelTimer;

  /// Releases the notifiers. Called by `AgentHub.dispose` after `disposed`.
  void dispose() {
    cancelTimer?.cancel();
    status.dispose();
    problem.dispose();
    canForceStop.dispose();
    canRetryPrompt.dispose();
    configOptions.dispose();
    bypassAcknowledged.dispose();
    preparingTurn.dispose();
    availableCommands.dispose();
    canSteer.dispose();
    suggestion.dispose();
  }

  @override
  String toString() => 'LiveSession($id, ${status.value.name})';
}
