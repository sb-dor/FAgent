import 'dart:async';

import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/chat_notifications/controller/chat_notifications_controller.dart';
import 'package:flutter_code_agent/chat_notifications/data/chat_notifications_repository.dart';
import 'package:flutter_code_agent/chat_notifications/models/chat_alert.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/until.dart';

final class _Repository implements IChatNotificationsRepository {
  final StreamController<SessionStatusChange> changes = StreamController<SessionStatusChange>();
  final StreamController<int> clicked = StreamController<int>();
  final Map<int, SessionStatus> now = <int, SessionStatus>{};
  final Map<int, int> projects = <int, int>{1: 10};

  Future<void> close() async {
    await changes.close();
    await clicked.close();
  }

  void move(SessionStatus from, SessionStatus to, {int chat = 1}) {
    now[chat] = to;
    changes.add((sessionId: chat, from: from, to: to));
  }

  @override
  Stream<SessionStatusChange> statusChanges() => changes.stream;

  @override
  Stream<int> clicks() => clicked.stream;

  @override
  Future<ChatAlert?> describe(int sessionId, SessionStatus status) async =>
      now[sessionId] != status &&
          !(status == SessionStatus.idle && now[sessionId] == SessionStatus.cold)
      ? null
      : ChatAlert(
          sessionId: sessionId,
          kind: status == SessionStatus.idle ? ChatAlertKind.finished : ChatAlertKind.permission,
          text: status.name,
        );

  @override
  Future<({int projectId, int sessionId})?> chatOf(int sessionId) async =>
      switch (projects[sessionId]) {
        final projectId? => (projectId: projectId, sessionId: sessionId),
        null => null,
      };

  @override
  Future<void> show({
    required int sessionId,
    required String title,
    required String body,
    required bool sound,
  }) async => throw StateError('refused');
}

void main() {
  late _Repository repository;
  late ChatNotificationsController controller;
  late List<Object> seen;
  var wanted = true;

  Future<void> settle([int milliseconds = 10]) =>
      Future<void>.delayed(Duration(milliseconds: milliseconds));

  setUp(() async {
    wanted = true;
    repository = _Repository();
    controller = ChatNotificationsController(
      repository: repository,
      isWanted: () => wanted,
      finishDelay: const Duration(milliseconds: 60),
    );
    seen = <Object>[];
    controller
      ..addListener(
        () => seen.add(switch (controller.state) {
          ChatNotifications$InitialState() => 'initial',
          ChatNotifications$AlertState(:final alert) => alert.text!,
          ChatNotifications$ClickedState(:final projectId, :final sessionId) => (
            projectId,
            sessionId,
          ),
        }),
      )
      ..watch();
    await settle();
  });

  tearDown(() async {
    controller.dispose();
    await repository.close();
  });

  test('a finished turn is told once the chat stays idle', () async {
    repository.move(SessionStatus.running, SessionStatus.idle);
    await settle();
    expect(seen, isEmpty);
    await until(() => seen.isNotEmpty);
    expect(seen, <Object>['idle']);
  });

  test('a turn that a queued message follows is not finished', () async {
    repository.move(SessionStatus.running, SessionStatus.idle);
    await settle();
    repository.move(SessionStatus.idle, SessionStatus.running);
    await settle(100);
    expect(seen, isEmpty);
  });

  test('a finished turn is told although its agent is restarted right after it', () async {
    repository
      ..move(SessionStatus.running, SessionStatus.idle)
      ..move(SessionStatus.idle, SessionStatus.cold);
    await until(() => seen.isNotEmpty);
    expect(seen, <Object>['idle']);
  });

  test('a request and a failure are told at once', () async {
    repository.move(SessionStatus.running, SessionStatus.awaitingPermission);
    await settle();
    repository.move(SessionStatus.running, SessionStatus.error);
    await settle();
    expect(seen, <Object>['awaitingPermission', 'error']);
  });

  test('what the user did, and a chat that only got ready, is not told', () async {
    repository
      ..move(SessionStatus.cancelling, SessionStatus.idle)
      ..move(SessionStatus.cancelling, SessionStatus.error)
      ..move(SessionStatus.creating, SessionStatus.idle)
      ..move(SessionStatus.idle, SessionStatus.cold)
      ..move(SessionStatus.cold, SessionStatus.error);
    await settle(100);
    expect(seen, isEmpty);
  });

  test('nothing is told while the app is in front', () async {
    wanted = false;
    repository
      ..move(SessionStatus.running, SessionStatus.awaitingPermission)
      ..move(SessionStatus.awaitingPermission, SessionStatus.idle);
    await settle(100);
    expect(seen, isEmpty);
  });

  test('a click opens the chat, one of a deleted chat does nothing', () async {
    repository.clicked
      ..add(2)
      ..add(1);
    await settle();
    expect(seen, <Object>[(10, 1)]);
  });

  test('a notification that fails does not stop the next one', () async {
    controller.show(sessionId: 1, title: 't', body: 'b', sound: false);
    await settle();
    repository.move(SessionStatus.running, SessionStatus.awaitingPermission);
    await settle();
    expect(seen, <Object>['awaitingPermission']);
  });
}
