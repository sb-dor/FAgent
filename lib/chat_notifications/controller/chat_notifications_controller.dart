import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/chat_notifications/data/chat_notifications_repository.dart';
import 'package:flutter_code_agent/chat_notifications/models/chat_alert.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:l/l.dart';

part 'chat_notifications_controller.freezed.dart';

@freezed
sealed class ChatNotificationsState with _$ChatNotificationsState {
  const factory ChatNotificationsState.initial() = ChatNotifications$InitialState;

  /// [alert] is to be shown; [count] tells repeated equal alerts apart.
  const factory ChatNotificationsState.alert({required ChatAlert alert, required int count}) =
      ChatNotifications$AlertState;

  /// The notification of a chat was clicked; [count] tells repeated clicks apart.
  const factory ChatNotificationsState.clicked({
    required int projectId,
    required int sessionId,
    required int count,
  }) = ChatNotifications$ClickedState;
}

/// Turns the chats' status changes into alerts, and clicks on notifications into chats to open.
///
/// A chat tells the user that its agent finished, waits, or stopped with a problem; not what the
/// user did themselves (Stop), and not a turn that a queued message follows at once.
final class ChatNotificationsController extends StateController<ChatNotificationsState>
    with SequentialControllerHandler {
  ChatNotificationsController({
    required this._repository,
    required this._isWanted,
    this._finishDelay = const Duration(milliseconds: 500),
    super.initialState = const ChatNotificationsState.initial(),
  });

  final IChatNotificationsRepository _repository;

  /// Whether the user is to be told right now: the app is in the background and the setting is on.
  final bool Function() _isWanted;

  /// How long a chat must stay idle to count as finished: a queued message starts the next turn
  /// right after the last one.
  final Duration _finishDelay;

  StreamSubscription<SessionStatusChange>? _changes;
  StreamSubscription<int>? _clicks;

  /// Chats that just became idle.
  final Map<int, Timer> _finishing = <int, Timer>{};
  var _count = 0;

  /// Starts listening.
  void watch() => handle(() async {
    await _changes?.cancel();
    await _clicks?.cancel();
    _changes = _repository.statusChanges().listen(_onChange);
    _clicks = _repository.clicks().listen(_onClick, onError: _log);
  });

  /// Shows a notification about chat [sessionId].
  void show({
    required int sessionId,
    required String title,
    required String body,
    required bool sound,
  }) => handle(
    () => _repository.show(sessionId: sessionId, title: title, body: body, sound: sound),
    error: (error, stackTrace) async => _log(error, stackTrace),
  );

  void _onChange(SessionStatusChange change) {
    final (:sessionId, :from, :to) = change;
    // The agent is restarted (its settings changed); the turn is finished all the same.
    if (to == SessionStatus.cold && _finishing.containsKey(sessionId)) return;
    _finishing.remove(sessionId)?.cancel();
    if (from == SessionStatus.cancelling) return;
    switch (to) {
      case SessionStatus.idle
          when from == SessionStatus.running || from == SessionStatus.awaitingPermission:
        _finishing[sessionId] = Timer(_finishDelay, () {
          _finishing.remove(sessionId);
          _alert(sessionId, to);
        });
      case SessionStatus.awaitingPermission:
        _alert(sessionId, to);
      case SessionStatus.error || SessionStatus.setupFailed || SessionStatus.needsAuth
          when from.isBusy && from != SessionStatus.forking:
        _alert(sessionId, to);
      case _:
        break;
    }
  }

  void _alert(int sessionId, SessionStatus status) {
    if (!_isWanted()) return;
    handle(() async {
      final alert = await _repository.describe(sessionId, status);
      if (alert != null) {
        setState(ChatNotificationsState.alert(alert: alert, count: ++_count));
      }
    }, error: (error, stackTrace) async => _log(error, stackTrace));
  }

  void _onClick(int sessionId) => handle(() async {
    final chat = await _repository.chatOf(sessionId);
    // The chat was deleted after its notification.
    if (chat == null) return;
    setState(
      ChatNotificationsState.clicked(
        projectId: chat.projectId,
        sessionId: chat.sessionId,
        count: ++_count,
      ),
    );
  }, error: (error, stackTrace) async => _log(error, stackTrace));

  /// A notification that failed is not worth a message in the app.
  void _log(Object error, [StackTrace? stackTrace]) => l.w('Notifications: $error', stackTrace);

  @override
  void dispose() {
    _changes?.cancel().ignore();
    _clicks?.cancel().ignore();
    for (final timer in _finishing.values) {
      timer.cancel();
    }
    _finishing.clear();
    super.dispose();
  }
}
