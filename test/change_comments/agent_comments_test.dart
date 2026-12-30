import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_tool.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/app_mcp_tools/data/comment_tool.dart';
import 'package:flutter_code_agent/change_comments/data/agent_comments_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory folder;
  late AppDatabase database;
  late AgentHub hub;
  late AgentCommentsRepositoryImpl comments;
  late CommentOnChangeTool tool;
  late int chat;
  late List<AgentComment> heard;

  Future<void> edit(String path, {String? before, String? after}) async {
    final live = await hub.session(chat);
    await live.store.addDurable(SessionEventOrigin.agent, 'tool_call', <String, Object?>{
      'params': <String, Object?>{
        'update': <String, Object?>{
          'toolCallId': 't${live.store.events.length}',
          'title': 'Edit',
          'kind': 'edit',
          'status': 'completed',
          'content': <Object?>[
            <String, Object?>{'type': 'diff', 'path': path, 'oldText': before, 'newText': after},
          ],
        },
      },
    });
  }

  Future<String> say(String path, String code, [String comment = 'Leaks']) async =>
      switch (await tool.call(
        (sessionId: chat, projectId: 1),
        <String, Object?>{'path': path, 'code': code, 'comment': comment},
      )) {
        AppMcpText() => 'ok',
        AppMcpError(:final message) => message,
        AppMcpImage() => 'image',
      };

  setUp(() async {
    folder = Directory.systemTemp.createTempSync('agent_comments');
    database = AppDatabase(NativeDatabase.memory());
    final project = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: folder.path, name: 'p'));
    chat = await database
        .into(database.sessionsTable)
        .insert(SessionsTableCompanion.insert(projectId: project, agentId: 'claude'));
    hub = AgentHub(
      database: database,
      environment: const ShellEnvironment(<String, String>{'PATH': '/usr/bin:/bin'}),
    );
    comments = AgentCommentsRepositoryImpl(hub: hub, database: database);
    tool = CommentOnChangeTool(comments: comments);
    heard = <AgentComment>[];
    final subscription = comments.comments().listen(heard.add);
    addTearDown(subscription.cancel);
  });

  tearDown(() async {
    await hub.dispose();
    await database.close();
    folder.deleteSync(recursive: true);
  });

  test('a finding goes to its line, whichever way the file is named', () async {
    final file = p.join(folder.path, 'lib', 'a.dart');
    await edit(file, before: 'one\ntwo', after: 'one\nthree');

    expect(await say('lib/a.dart', 'three', ' Leaks '), 'ok');
    expect(await say(file, 'three'), 'ok');
    expect(await say(p.join(folder.resolveSymbolicLinksSync(), 'lib', 'a.dart'), 'three'), 'ok');
    await pumpEventQueue();

    expect(heard, hasLength(3));
    expect(heard.map((it) => it.sessionId).toSet(), <int>{chat});
    expect(heard.map((it) => it.comment.place).toSet(), hasLength(1));
    final comment = heard.first.comment;
    expect(comment.place.path, file);
    expect(comment.place.line, 2);
    expect(comment.text, 'Leaks');
    expect(comment.isOfAgent, isTrue);
  });

  test('a finding of a side question goes to the chat it is beside', () async {
    final main = chat;
    final project = await database.select(database.projectsTable).getSingle();
    chat = await database
        .into(database.sessionsTable)
        .insert(
          SessionsTableCompanion.insert(
            projectId: project.id,
            agentId: 'claude',
            sideOf: Value<int?>(main),
          ),
        );
    await edit(p.join(folder.path, 'a.dart'), before: '', after: 'x');
    expect(await say('a.dart', 'x'), 'ok');
    await pumpEventQueue();
    expect(heard.single.sessionId, main);
  });

  test('the agent hears why a finding has no line', () async {
    await edit(p.join(folder.path, 'a.dart'), before: '', after: 'x\n}\ny\n}');

    expect(await say('b.dart', 'x'), contains('The files it changed: a.dart'));
    expect(await say('a.dart', 'z'), contains('No change of this chat to a.dart has this code'));
    expect(await say('a.dart', '}'), contains('has this code 2 times'));
    expect(await say('a.dart', 'y\n}'), 'ok');
    expect(await say('a.dart', 'x', ' '), 'The comment argument is required');
    await pumpEventQueue();
    expect(heard, hasLength(1));
  });

  test('a file changed by a command has no lines to comment on', () async {
    final live = await hub.session(chat);
    await live.store.addDurable(SessionEventOrigin.app, 'turn_files', <String, Object?>{
      'root': folder.path,
      'files': <Object?>[
        <String, Object?>{'path': 'pubspec.lock', 'status': 'modified'},
      ],
    });
    expect(await say('pubspec.lock', 'x'), contains('changed by a command'));
  });

  test('nobody hears a comment after the subscription is cancelled', () async {
    final later = <AgentComment>[];
    final subscription = comments.comments().listen(later.add);
    await subscription.cancel();
    await edit(p.join(folder.path, 'a.dart'), before: 'a', after: 'b');
    expect(await say('a.dart', 'b'), 'ok');
    await pumpEventQueue();
    expect(later, isEmpty);
    expect(heard, hasLength(1));
  });
}
