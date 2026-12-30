import 'package:flutter_code_agent/_core/acp/session_problem.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/chat_usage.dart';
import 'package:flutter_code_agent/prompt_sending/models/slash_command.dart';
import 'package:flutter_code_agent/session_config/models/config_option.dart';
import 'package:meta/meta.dart';

/// {@template chat_view}
/// Everything the chat screen shows at one moment.
/// {@endtemplate}
@immutable
class ChatView {
  /// {@macro chat_view}
  const ChatView({
    required this.sessionId,
    required this.agentId,
    required this.items,
    required this.status,
    this.problem,
    this.canForceStop = false,
    this.canRetryPrompt = false,
    this.configOptions = const <ConfigOption>[],
    this.bypassBlocked = false,
    this.preparingTurn = false,
    this.commands = const <SlashCommand>[],
    this.usage = ChatUsage.empty,
    this.canSteer = false,
    this.suggestion,
  });

  /// `sessions.id`.
  final int sessionId;

  /// Agent that runs the chat.
  final String agentId;

  /// The feed.
  final List<ChatItem> items;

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

  /// The mode is `bypassPermissions` and the user has not allowed it for this
  /// chat: prompts are blocked.
  final bool bypassBlocked;

  /// The turn's prompt is not sent yet.
  final bool preparingTurn;

  /// Slash commands of the agent (the app's own are not included).
  final List<SlashCommand> commands;

  /// The context, tokens and cost the agent reported.
  final ChatUsage usage;

  /// The agent takes messages into a running turn.
  final bool canSteer;

  /// The next message as the agent suggests it; `null` without one.
  final String? suggestion;

  /// A queued message can go into the turn that runs now.
  bool get takesMessageNow =>
      canSteer &&
      !preparingTurn &&
      !bypassBlocked &&
      (status == SessionStatus.running || status == SessionStatus.awaitingPermission);

  /// The latest request to the user that still waits for an answer, a [PermissionItem] or a
  /// [QuestionItem]: the one the keyboard answers.
  ChatItem? get pendingRequest => items
      .where(
        (item) => switch (item) {
          PermissionItem(:final state) => state == PermissionState.pending,
          QuestionItem(:final state) => state == QuestionState.pending,
          _ => false,
        },
      )
      .lastOrNull;

  /// [pendingRequest] when it is a permission.
  PermissionItem? get pendingPermission => switch (pendingRequest) {
    final PermissionItem item => item,
    _ => null,
  };

  /// [pendingRequest] when it is a question.
  QuestionItem? get pendingQuestion => switch (pendingRequest) {
    final QuestionItem item => item,
    _ => null,
  };

  /// Agent settings can be changed in this status.
  bool get canChangeConfig => switch (status) {
    SessionStatus.idle || SessionStatus.running || SessionStatus.awaitingPermission => true,
    _ => false,
  };

  /// The texts the user sent, the oldest first; one sent twice in a row is there once.
  List<String> get sentTexts {
    final texts = <String>[];
    for (final item in items) {
      if (item is! UserMessageItem) continue;
      final text = item.text.trim();
      if (text.isNotEmpty && text != texts.lastOrNull) texts.add(text);
    }
    return texts;
  }

  /// The chat already has a message of the user, so its agent can no longer be changed.
  bool get agentLocked => items.any((item) => item is UserMessageItem);

  /// The chat's agent can still be changed: no message was sent, and the chat is not starting,
  /// creating its agent session or running (a first message may be on its way before it is
  /// journaled). A chat that failed to set up (`error`, `setupFailed`) can too: a chat with a
  /// message is locked by [agentLocked], and the hub refuses one that has an agent session.
  bool get agentChangeable =>
      !agentLocked &&
      switch (status) {
        SessionStatus.cold ||
        SessionStatus.idle ||
        SessionStatus.needsAuth ||
        SessionStatus.error ||
        SessionStatus.setupFailed => true,
        _ => false,
      };
}
