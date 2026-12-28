import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/notifications/system_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const methods = MethodChannel('flutter_code_agent/notifications');
  const events = EventChannel('flutter_code_agent/notification_clicks');

  test('a notification goes to the native side with its chat', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(methods, null));

    await SystemNotifications().show(chatId: 7, title: 'Cart', body: 'Finished', sound: false);

    expect(calls.single.method, 'show');
    expect(calls.single.arguments, <String, Object?>{
      'id': 7,
      'title': 'Cart',
      'body': 'Finished',
      'sound': false,
    });
  });

  test('a click brings the chat; anything else is skipped', () async {
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (arguments, sink) => sink
          ..success(7)
          ..success('seven')
          ..success(8),
      ),
    );
    addTearDown(() => messenger.setMockStreamHandler(events, null));

    expect(await SystemNotifications().clicks.take(2).toList(), <int>[7, 8]);
  });
}
