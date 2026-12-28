import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_context.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_agent_binary.dart';

/// Completes when [notifier] reaches a value matching [test].
Future<void> _until<T>(ValueListenable<T> notifier, bool Function(T value) test) {
  if (test(notifier.value)) return Future<void>.value();
  final done = Completer<void>();
  void listener() {
    if (test(notifier.value) && !done.isCompleted) done.complete();
  }

  notifier.addListener(listener);
  return done.future
      .timeout(const Duration(seconds: 15))
      .whenComplete(() => notifier.removeListener(listener));
}

void main() {
  late Directory temp;
  late AgentDefinition compiled;
  late ShellEnvironment environment;
  late AppDatabase database;
  late int projectId;
  late File requests;
  final hubs = <AgentHub>[];

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('agent_hub_suggestion_test');
    compiled = await compileFakeAgent(temp);
    environment = await ShellEnvironment.resolve();
  });

  tearDownAll(() => temp.deleteSync(recursive: true));

  setUp(() async {
    requests = File('${temp.path}/requests-${DateTime.now().microsecondsSinceEpoch}.jsonl');
    database = AppDatabase(NativeDatabase.memory());
    projectId = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: temp.path, name: 'project'));
  });

  tearDown(() async {
    for (final hub in hubs) {
      await hub.dispose();
    }
    hubs.clear();
    await database.close();
  });

  AgentHub newHub({
    SessionContextProvider? sessionContext,
    RulesChannel rulesChannel = RulesChannel.firstMessage,
    Map<String, String> agentEnvironment = const <String, String>{},
  }) {
    final agent = AgentDefinition(
      id: 'fake',
      displayName: compiled.displayName,
      executable: compiled.executable,
      loginArguments: compiled.loginArguments,
      rulesChannel: rulesChannel,
      environment: <String, String>{'FAKE_AGENT_REQUESTS_FILE': requests.path, ...agentEnvironment},
    );
    final hub = AgentHub(
      database: database,
      environment: environment,
      agents: <String, AgentDefinition>{'fake': agent},
      sessionContext: sessionContext,
      connector: (definition, onPermission) => AgentConnection.start(
        definition: definition,
        environment: environment,
        onPermissionRequest: onPermission,
        initializeTimeout: const Duration(seconds: 20),
      ),
      cancelTimeout: const Duration(seconds: 1),
    );
    hubs.add(hub);
    return hub;
  }

  Future<int> newChat({String? acpSessionId}) => database
      .into(database.sessionsTable)
      .insert(
        SessionsTableCompanion.insert(
          projectId: projectId,
          agentId: 'fake',
          acpSessionId: acpSessionId == null
              ? const Value<String?>.absent()
              : Value<String?>(acpSessionId),
        ),
      );

  test('a suggestion that comes after the turn is kept, but not in the journal', () async {
    final hub = newHub();
    final live = await hub.session(await newChat());
    expect(live.suggestion.value, isNull);

    await hub.prompt(live.id, 'suggest run the tests');
    await _until(live.suggestion, (suggestion) => suggestion != null);
    expect(live.suggestion.value, 'run the tests');
    expect(live.store.events.map((event) => event.kind), isNot(contains('_claude/sdkMessage')));
  });

  test('the next prompt forgets it', () async {
    final hub = newHub();
    final live = await hub.session(await newChat());
    await hub.prompt(live.id, 'suggest run the tests');
    await _until(live.suggestion, (suggestion) => suggestion != null);

    await hub.prompt(live.id, 'echo hi');
    expect(live.suggestion.value, isNull);
  });

  test('one that the agent worked on after is late, and forgotten', () async {
    final hub = newHub();
    final live = await hub.session(await newChat());
    final seen = <String?>[];
    live.suggestion.addListener(() => seen.add(live.suggestion.value));

    await hub.prompt(live.id, 'suggest-first run the tests');
    expect(seen, <String?>['run the tests', null]);
  });

  test('an empty one is none', () async {
    final hub = newHub();
    final live = await hub.session(await newChat());
    var changes = 0;
    live.suggestion.addListener(() => changes++);
    await hub.prompt(live.id, 'suggest-first  ');
    expect(changes, 0);
  });
}
