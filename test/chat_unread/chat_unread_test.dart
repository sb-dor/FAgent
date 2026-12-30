import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat_unread/controller/chat_unread_controller.dart';
import 'package:flutter_code_agent/chat_unread/data/chat_unread_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_system_notifications.dart';

void main() {
  late AppDatabase database;
  late StreamController<SessionStatusChange> changes;
  late ChatUnreadRepositoryImpl repository;
  late ChatUnreadController controller;
  late MemorySystemNotifications notifications;
  late int cart;
  late int menu;
  late int aside;

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    changes = StreamController<SessionStatusChange>.broadcast();
    notifications = MemorySystemNotifications();
    repository = ChatUnreadRepositoryImpl(
      database: database,
      statusChanges: changes.stream,
      notifications: notifications,
    );
    controller = ChatUnreadController(repository: repository, finishDelay: Duration.zero)..watch();
    final project = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: '/work/shop', name: 'shop'));
    Future<int> add({int? sideOf}) => database
        .into(database.sessionsTable)
        .insert(
          SessionsTableCompanion.insert(
            projectId: project,
            agentId: 'claude',
            sideOf: Value<int?>(sideOf),
          ),
        );
    cart = await add();
    menu = await add();
    aside = await add(sideOf: cart);
  });

  tearDown(() async {
    controller.dispose();
    await changes.close();
    await database.close();
  });

  Future<Set<int>> unread() async => <int>{
    for (final chat in await database.select(database.sessionsTable).get())
      if (chat.unreadAt != null) chat.id,
  };

  Future<void> finish(int chat) async {
    changes.add((sessionId: chat, from: SessionStatus.running, to: SessionStatus.idle));
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }

  test('news of a chat that is not open marks it until it is opened', () async {
    controller.look(menu);
    await finish(cart);
    expect(await unread(), <int>{cart});

    controller.look(cart);
    await pumpEventQueue();
    expect(await unread(), isEmpty);
  });

  test('the open chat is read, but not once another screen is open', () async {
    controller.look(cart);
    await finish(cart);
    expect(await unread(), isEmpty);

    controller.look(null);
    await finish(cart);
    expect(await unread(), <int>{cart});
  });

  test('a side chat marks the chat it is beside', () async {
    controller.look(cart);
    await finish(aside);
    expect(await unread(), isEmpty);

    controller.look(menu);
    await finish(aside);
    expect(await unread(), <int>{cart});
  });

  test('the user marks a chat, the open one too', () async {
    controller
      ..look(cart)
      ..mark(cart, isUnread: true);
    await pumpEventQueue();
    expect(await unread(), <int>{cart});
    controller.mark(cart, isUnread: false);
    await pumpEventQueue();
    expect(await unread(), isEmpty);
  });

  group('while another app is in front', () {
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

    test('the open chat has news too, until the user is back', () async {
      controller
        ..look(cart)
        ..setInFront(isInFront: false);
      await finish(cart);
      expect(await unread(), <int>{cart});

      controller.setInFront(isInFront: true);
      await settle();
      expect(await unread(), isEmpty);
    });

    test('a mark of the user stays when they come back', () async {
      controller
        ..look(cart)
        ..mark(cart, isUnread: true)
        ..setInFront(isInFront: false)
        ..setInFront(isInFront: true);
      await settle();
      expect(await unread(), <int>{cart});
    });

    test('the Dock shows how many chats have news', () async {
      controller.look(cart);
      await finish(menu);
      expect(notifications.badges, isEmpty);

      controller.setInFront(isInFront: false);
      await settle();
      expect(notifications.badges, <int>[1]);
      await finish(cart);
      expect(notifications.badges, <int>[1, 2]);

      controller.setInFront(isInFront: true);
      await settle();
      expect(notifications.badges, <int>[1, 2, 0]);
    });

    test('an archived chat does not count, and the user can want no badge', () async {
      await finish(cart);
      await finish(menu);
      await (database.update(database.sessionsTable)..where((s) => s.id.equals(menu))).write(
        SessionsTableCompanion(archivedAt: Value<DateTime?>(DateTime(2026))),
      );
      controller.setInFront(isInFront: false);
      await settle();
      expect(notifications.badges.last, 1);

      controller
        ..setInFront(isInFront: true)
        ..setInFront(isInFront: false, showBadge: false);
      await finish(cart);
      expect(notifications.badges.last, 0);
    });
  });

  test('a deleted chat has no news, and does not stop the others', () async {
    await finish(99);
    await finish(cart);
    expect(await unread(), <int>{cart});
  });
}
