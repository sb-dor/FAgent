import 'dart:async';

import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/question_form.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/notifications/system_notifications.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/chat_transcript.dart';
import 'package:flutter_code_agent/chat_notifications/models/chat_alert.dart';

/// What the chats have to tell the user, and the system's notifications about it.
abstract interface class IChatNotificationsRepository {
  /// Status changes of every chat. Ends when the hub is disposed or the subscription is cancelled.
  Stream<SessionStatusChange> statusChanges();

  /// Ids of the chats whose notifications were clicked.
  Stream<int> clicks();

  /// What chat [sessionId] tells the user in [status]; `null` when it is no longer in that status,
  /// was deleted, or has nothing to tell. A finished turn (`idle`) is told also when its agent was
  /// shut down since.
  Future<ChatAlert?> describe(int sessionId, SessionStatus status);

  /// The chat to open for chat [sessionId], and its project: a side chat is shown over the chat it
  /// is beside. `null` when it was deleted.
  Future<({int projectId, int sessionId})?> chatOf(int sessionId);

  /// Shows a notification about chat [sessionId].
  Future<void> show({
    required int sessionId,
    required String title,
    required String body,
    required bool sound,
  });
}

/// [IChatNotificationsRepository] over the agent hub, the database and the system.
final class ChatNotificationsRepositoryImpl implements IChatNotificationsRepository {
  /// Creates the repository.
  ChatNotificationsRepositoryImpl({
    required this._hub,
    required this._database,
    required this._notifications,
  });

  final AgentHub _hub;
  final AppDatabase _database;
  final ISystemNotifications _notifications;

  /// macOS shows a few lines at most.
  static const int _maxText = 200;

  @override
  Stream<SessionStatusChange> statusChanges() => _follow(_hub.statusChanges);

  @override
  Stream<int> clicks() => _follow(_notifications.clicks);

  @override
  Future<ChatAlert?> describe(int sessionId, SessionStatus status) async {
    final chat = await _chat(sessionId);
    if (chat == null) return null;
    final live = await _hub.session(sessionId);
    final now = live.status.value;
    // After a finished turn its agent may be gone already.
    final finished = status == SessionStatus.idle && now == SessionStatus.cold;
    if (now != status && !finished) return null;
    final (kind, text) = switch (status) {
      SessionStatus.idle => (ChatAlertKind.finished, null),
      SessionStatus.awaitingPermission => _waiting(live),
      SessionStatus.needsAuth => (ChatAlertKind.needsAuth, null),
      SessionStatus.error ||
      SessionStatus.setupFailed => (ChatAlertKind.failed, live.problem.value?.message),
      _ => (null, null),
    };
    return kind == null
        ? null
        : ChatAlert(sessionId: sessionId, kind: kind, title: chat.title, text: _line(text));
  }

  @override
  Future<({int projectId, int sessionId})?> chatOf(int sessionId) async {
    final chat = await _chat(sessionId);
    return chat == null ? null : (projectId: chat.projectId, sessionId: chat.sideOf ?? chat.id);
  }

  @override
  Future<void> show({
    required int sessionId,
    required String title,
    required String body,
    required bool sound,
  }) => _notifications.show(chatId: sessionId, title: title, body: body, sound: sound);

  Future<SessionRow?> _chat(int sessionId) => (_database.select(
    _database.sessionsTable,
  )..where((session) => session.id.equals(sessionId))).getSingleOrNull();

  /// The latest open request of [live], as its card words it.
  (ChatAlertKind?, String?) _waiting(LiveSession live) {
    final open = _hub.permissions.pendingFor(live.id).toSet();
    final items = ChatTranscript.fold(live.store.events, openPermissionIds: open);
    for (final item in items.reversed) {
      switch (item) {
        case PermissionItem(:final requestId, :final command, :final title)
            when open.contains(requestId):
          return (ChatAlertKind.permission, command ?? title);
        case QuestionItem(:final requestId, :final form) when open.contains(requestId):
          // An agent that asks several things says only "answer the questions" in the message.
          final question = switch (form.fields.firstOrNull) {
            QuestionChoiceField(:final question) => question,
            _ => null,
          };
          return (ChatAlertKind.question, question ?? form.message);
        case _:
          break;
      }
    }
    return (null, null);
  }

  /// The first line of [text] with something in it, cut to [_maxText].
  static String? _line(String? text) {
    final line = text
        ?.split('\n')
        .map((line) => line.trim())
        .where((l) => l.isNotEmpty)
        .firstOrNull;
    if (line == null || line.runes.length <= _maxText) return line;
    return '${String.fromCharCodes(line.runes.take(_maxText))}…';
  }

  /// [source] as a stream of its own that closes with it or with its listener.
  static Stream<T> _follow<T>(Stream<T> source) {
    final controller = StreamController<T>();
    StreamSubscription<T>? subscription;
    controller
      ..onListen = () {
        subscription = source.listen(
          controller.add,
          onError: controller.addError,
          onDone: () {
            if (!controller.isClosed) controller.close();
          },
        );
      }
      ..onCancel = () async {
        await subscription?.cancel();
        if (!controller.isClosed) await controller.close();
      };
    return controller.stream;
  }
}
