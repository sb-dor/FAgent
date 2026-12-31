import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/prompt_history/data/prompt_history_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase database;
  late PromptHistoryRepositoryImpl repository;
  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    repository = PromptHistoryRepositoryImpl(database: database);
  });
  tearDown(() => database.close());

  Future<int> project(String name, {int? parentId}) => database
      .into(database.projectsTable)
      .insert(
        ProjectsTableCompanion.insert(path: '/$name', name: name, parentId: Value<int?>(parentId)),
      );
  Future<int> chat(int projectId) => database
      .into(database.sessionsTable)
      .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));
  var seq = 0;
  Future<void> event(int chat, Object? payload, {String kind = SessionEventKind.prompt}) => database
      .into(database.sessionEventsTable)
      .insert(
        SessionEventsTableCompanion.insert(
          sessionId: chat,
          seq: ++seq,
          origin: 'user',
          kind: kind,
          payload: jsonEncode(payload),
          createdAt: Value<DateTime>(DateTime(2026).add(Duration(minutes: seq))),
        ),
      );
  Future<void> say(int chat, String text) => event(chat, <String, Object?>{
    'prompt': <Object?>[
      <String, Object?>{'type': 'text', 'text': text},
      <String, Object?>{'type': 'resource_link', 'uri': 'file:///a', 'name': 'a'},
    ],
  });

  test('the messages of the project and its copies, the latest first, each once', () async {
    final shop = await project('shop');
    final copy = await project('shop-copy', parentId: shop);
    final other = await project('other');
    final (first, second, copied) = (await chat(shop), await chat(shop), await chat(copy));
    await say(first, 'run the tests');
    await say(second, 'fix the login');
    await say(copied, ' run the tests\n');
    await say(await chat(other), 'not ours');
    await event(first, <String, Object?>{'x': 1}, kind: 'agent_message_chunk');
    await event(first, <String, Object?>{'prompt': 'broken'});
    await event(first, <String, Object?>{
      'prompt': <Object?>[
        <String, Object?>{'type': 'image', 'data': 'x'},
      ],
    });

    const all = <String>['run the tests', 'fix the login'];
    expect(await repository.sent(shop), all);
    // The chat of a copy finds those of its project too.
    expect(await repository.sent(copy), all);
    expect(await repository.sent(99), isEmpty);
  });

  test('stops at the limit, not at the repeated ones', () async {
    final chatId = await chat(await project('shop'));
    for (var i = 0; i < 300; i++) {
      await say(chatId, 'message ${i ~/ 100}');
    }
    expect(await repository.sent(1, limit: 2), <String>['message 2', 'message 1']);
  });
}
