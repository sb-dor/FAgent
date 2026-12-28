import 'package:control/control.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:flutter_code_agent/chat_notifications/controller/chat_notifications_controller.dart';
import 'package:flutter_code_agent/chat_notifications/data/chat_notifications_repository.dart';
import 'package:flutter_code_agent/chat_notifications/models/chat_alert.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';

/// {@template chat_notifications_listener}
/// While the app is in the background, tells the user through the system what the chats need: an
/// agent finished, waits for an answer, or stopped. A click on the notification opens its chat.
/// {@endtemplate}
class ChatNotificationsListener extends StatefulWidget {
  /// {@macro chat_notifications_listener}
  const ChatNotificationsListener({
    required this.isEnabled,
    required this.onOpenChat,
    required this.child,
    super.key,
  });

  /// Whether the user wants notifications (asked at every alert).
  final ValueGetter<bool> isEnabled;

  /// Opens a chat whose notification was clicked.
  final void Function(int projectId, int sessionId) onOpenChat;

  /// The window.
  final Widget child;

  @override
  State<ChatNotificationsListener> createState() => _ChatNotificationsListenerState();
}

class _ChatNotificationsListenerState extends State<ChatNotificationsListener> {
  late final ChatNotificationsController _controller;

  @override
  void initState() {
    super.initState();
    final dependencies = Dependencies.of(context);
    _controller = ChatNotificationsController(
      repository: ChatNotificationsRepositoryImpl(
        hub: dependencies.agentHub,
        database: dependencies.database,
        notifications: dependencies.systemNotifications,
      ),
      isWanted: () => widget.isEnabled() && _inBackground,
    )..watch();
  }

  /// Another app is in front. Unknown until the system first says so: then the app is in front.
  static bool get _inBackground => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed => false,
    _ => true,
  };

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _show(ChatAlert alert) {
    final localization = Localization.of(context);
    final text = alert.text;
    _controller.show(
      sessionId: alert.sessionId,
      title: alert.title.isEmpty ? localization.untitledChat : alert.title,
      body: switch (alert.kind) {
        ChatAlertKind.finished => localization.notificationFinished,
        ChatAlertKind.permission when text != null => localization.notificationPermission(text),
        ChatAlertKind.permission => localization.statusAwaitingPermission,
        ChatAlertKind.question => text ?? localization.statusAwaitingAnswer,
        ChatAlertKind.failed when text != null => localization.notificationFailed(text),
        ChatAlertKind.failed => localization.problemTitle,
        ChatAlertKind.needsAuth => localization.problemNeedsAuth,
      },
      sound: alert.kind != ChatAlertKind.finished,
    );
  }

  @override
  Widget build(BuildContext context) =>
      StateConsumer<ChatNotificationsController, ChatNotificationsState>(
        controller: _controller,
        buildWhen: (previous, current) => false,
        listener: (context, controller, previous, current) {
          switch (current) {
            case ChatNotifications$InitialState():
              break;
            case ChatNotifications$AlertState(:final alert):
              _show(alert);
            case ChatNotifications$ClickedState(:final projectId, :final sessionId):
              widget.onOpenChat(projectId, sessionId);
          }
        },
        child: widget.child,
      );
}
