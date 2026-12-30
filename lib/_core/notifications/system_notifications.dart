import 'package:flutter/services.dart';

/// Notifications of the operating system about chats.
abstract interface class ISystemNotifications {
  /// Shows a notification about chat [chatId]; it takes the place of the chat's previous one.
  /// [sound] plays the system's sound with it.
  Future<void> show({
    required int chatId,
    required String title,
    required String body,
    required bool sound,
  });

  /// Shows [count] on the icon of the app in the Dock; nothing for 0.
  Future<void> setBadge(int count);

  /// Ids of the chats whose notifications were clicked (broadcast). The app is in front by then.
  Stream<int> get clicks;
}

/// {@template system_notifications}
/// [ISystemNotifications] over the app's own native code (`macos/Runner/ChatNotifications.swift`).
///
/// macOS asks the user for permission at the first notification. When it refuses, the Dock icon
/// bounces instead.
/// {@endtemplate}
final class SystemNotifications implements ISystemNotifications {
  /// {@macro system_notifications}
  SystemNotifications();

  static const MethodChannel _methods = MethodChannel('flutter_code_agent/notifications');
  static const EventChannel _events = EventChannel('flutter_code_agent/notification_clicks');

  @override
  Future<void> show({
    required int chatId,
    required String title,
    required String body,
    required bool sound,
  }) => _methods.invokeMethod<void>('show', <String, Object?>{
    'id': chatId,
    'title': title,
    'body': body,
    'sound': sound,
  });

  @override
  Future<void> setBadge(int count) => _methods.invokeMethod<void>('badge', count);

  @override
  late final Stream<int> clicks = _events
      .receiveBroadcastStream()
      .where((event) => event is int)
      .cast<int>();
}
