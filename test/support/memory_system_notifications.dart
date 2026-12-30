import 'dart:async';

import 'package:flutter_code_agent/_core/notifications/system_notifications.dart';

/// Notifications kept in memory; [click] acts as the user's click on one.
final class MemorySystemNotifications implements ISystemNotifications {
  final StreamController<int> _clicks = StreamController<int>.broadcast();

  /// What was shown, in order.
  final List<({int chatId, String title, String body, bool sound})> shown =
      <({int chatId, String title, String body, bool sound})>[];

  /// The numbers shown on the Dock icon, in order; 0 for none.
  final List<int> badges = <int>[];

  /// Clicks the notification of chat [chatId].
  void click(int chatId) => _clicks.add(chatId);

  @override
  Stream<int> get clicks => _clicks.stream;

  @override
  Future<void> setBadge(int count) async => badges.add(count);

  @override
  Future<void> show({
    required int chatId,
    required String title,
    required String body,
    required bool sound,
  }) async => shown.add((chatId: chatId, title: title, body: body, sound: sound));
}
