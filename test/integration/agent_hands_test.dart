// Opt-in: a real agent uses a real app through the app's MCP server, and the test answers the cards.
//
//   FLUTTER_AGENT_TEST=1 flutter test test/integration/agent_hands_test.dart
//
// HANDS_AGENT is `codex` (the default) or `claude`; CODEX_TEST_MODEL picks a model of the account.
// Needs network, Node.js 22+ and a signed-in agent; it spends a small turn. The app runs without a
// window (`flutter-tester`). Never prints the account.
@Tags(<String>['agent'])
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_server.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_tokens.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_tool.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/flutter_daemon/flutter_executable.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/app_hands/data/app_call_describer.dart';
import 'package:flutter_code_agent/app_hands/data/app_hands_repository.dart';
import 'package:flutter_code_agent/app_mcp_tools/data/hands_tools.dart';
import 'package:flutter_code_agent/app_mcp_tools/data/run_tools.dart';
import 'package:flutter_code_agent/app_run/data/app_run_repository.dart';
import 'package:flutter_code_agent/app_run/models/device.dart';
import 'package:flutter_code_agent/app_run/models/run_state.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/chat_transcript.dart';
import 'package:flutter_code_agent/mcp_servers/data/mcp_servers_repository.dart';
import 'package:flutter_code_agent/session_context/data/session_context_repository.dart';
import 'package:flutter_code_agent/skills/data/builtin_knowledge.dart';
import 'package:flutter_code_agent/skills/data/chat_skills_repository.dart';
import 'package:flutter_code_agent/skills/data/skills_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/scripted_mcp_probe.dart';

final class _NoKnowledge implements IBuiltinKnowledge {
  @override
  Future<Map<String, String>> load() async => const <String, String>{};
}

void main() {
  final enabled = Platform.environment['FLUTTER_AGENT_TEST'] == '1';
  final agentId = Platform.environment['HANDS_AGENT'] ?? 'codex';
  // The default mode of Codex, `agent`, has its own reviewer instead of the user.
  const codexMode = 'workspace-write';

  test('$agentId sees the app, asks once and uses it', () async {
    final temp = Directory.systemTemp.createTempSync('agent_hands');
    final environment = await ShellEnvironment.resolve();
    final flutter = flutterExecutableFor(null, which: environment.which)!;
    final project = p.join(temp.path, 'hands_probe');
    final created = await Process.run(flutter, <String>[
      'create',
      '--platforms=macos',
      '--project-name',
      'hands_probe',
      project,
    ], environment: environment.variables);
    expect(created.exitCode, 0, reason: '${created.stderr}');
    File(p.join(project, 'lib', 'main.dart')).writeAsStringSync(_app);

    final database = AppDatabase(NativeDatabase.memory());
    final projectId = await database
        .into(database.projectsTable)
        .insert(ProjectsTableCompanion.insert(path: project, name: 'hands_probe'));
    final runs = AppRunRepositoryImpl(
      projectPath: (_) async => project,
      flutter: (_) => flutter,
      environment: environment.variables,
    );
    final hands = AppHandsRepositoryImpl(currentRun: runs.currentRun, watchRun: runs.watchRun);
    final tokens = AppMcpTokens(database: database);
    final server = AppMcpServerImpl(
      tokens: tokens,
      tools: <AppMcpTool>[
        AppStatusTool(runs: runs),
        ...handsTools(hands: hands, runs: runs),
      ],
      instructions: appMcpInstructions,
    );
    await server.start();
    final context = SessionContextRepositoryImpl(
      database: database,
      promptSuggestions: () async => false,
      appServer: server,
      tokens: tokens,
      skills: SkillsRepositoryImpl(
        database: database,
        builtin: _NoKnowledge(),
        userRoot: p.join(temp.path, 'support'),
      ),
      chatSkills: ChatSkillsRepositoryImpl(database: database),
      mcpServers: McpServersRepositoryImpl(
        database: database,
        appServer: server,
        probe: ScriptedMcpProbe(),
        flutter: () async => null,
      ),
      environment: environment,
    );
    final hub = AgentHub(
      database: database,
      environment: environment,
      agents: <String, AgentDefinition>{
        for (final agent in AgentDefinition.builtins) agent.id: agent,
      },
      sessionDefaults: (id) async => <String, String>{if (id == 'codex') 'mode': codexMode},
      setupTimeout: const Duration(minutes: 3),
      describeAppCall: appCallDescriber(hands: hands, projectOf: (_) async => projectId),
      sessionContext: (sessionId, agent, initializeResult) => context.forSession(
        sessionId: sessionId,
        agent: agent,
        initializeResult: initializeResult,
      ),
    );
    addTearDown(() async {
      await hub.dispose();
      await server.close();
      await hands.dispose();
      await runs.stop(projectId);
      await runs.dispose();
      await database.close();
      temp.deleteSync(recursive: true);
    });

    await runs.start(
      projectId,
      device: const Device(
        id: 'flutter-tester',
        name: 'flutter-tester',
        platform: DevicePlatform.macos,
        kind: DeviceKind.running,
      ),
      mode: BuildMode.debug,
      target: 'lib/main.dart',
    );
    while (runs.currentRun(projectId) is! RunRunning) {
      if (runs.currentRun(projectId) is RunFailed) fail('The run failed.');
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }

    final chat = await database
        .into(database.sessionsTable)
        .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: agentId));
    final live = await hub.session(chat);
    final cards = <String>[];
    final answered = <String>{};
    final watch = Timer.periodic(const Duration(milliseconds: 100), (_) {
      for (final item in ChatTranscript.fold(
        live.store.events,
        openPermissionIds: hub.permissions.pendingFor(chat).toSet(),
      ).whereType<PermissionItem>()) {
        if (item.state != PermissionState.pending || !answered.add(item.requestId)) continue;
        final names = item.options.map((option) => '${option.name}:${option.kind}').join(', ');
        cards.add(item.title);
        debugPrint('CARD ${item.title} | $names');
        final always = item.options.where((option) => option.kind == 'allow_always').firstOrNull;
        Future<void>.microtask(
          () => hub.resolvePermission(
            chat,
            item.requestId,
            item.action == null
                ? item.rejectOption!.optionId
                : (always ?? item.acceptOption!).optionId,
          ),
        );
      }
    });

    const limit = Duration(minutes: 3);
    addTearDown(watch.cancel);
    final model = Platform.environment['CODEX_TEST_MODEL'];
    if (model != null && agentId == 'codex') {
      await hub.prompt(chat, 'Reply with OK only.').timeout(limit);
      await hub.setConfigOption(chat, 'model', model);
    }
    final before = live.store.events.length;
    await hub
        .prompt(
          chat,
          'The app of this project is running. Use only the tools of flutter_code_agent; do not '
          'read or change files and run no commands. Type Ann into the Name field, tap Add twice, '
          'then tap Greet. Reply with the greeting the app shows.',
        )
        .timeout(limit);

    final events = live.store.events.skip(before).toList();
    final reply = <String>[
      for (final event in events)
        if (event.kind == 'agent_message_chunk')
          if (event.payload case {'params': {'update': {'content': {'text': final String text}}}})
            text,
    ].join();
    debugPrint('REPLY $reply');
    debugPrint('KINDS ${events.map((e) => e.kind).toSet()}');
    debugPrint((await hands.screen(projectId)).forAgent());
    expect(reply, contains('Hello Ann, count 2'));
    expect(cards, hasLength(1), reason: 'the first card allows the rest');
    expect(cards.single, isNot(contains('mcp')));
    expect(
      events.where((e) => e.kind == SessionEventKind.permissionRequest),
      hasLength(greaterThan(1)),
      reason: 'the other calls asked too, and the app answered',
    );
  }, skip: enabled ? false : 'Talks to a real agent; set FLUTTER_AGENT_TEST=1');
}

const String _app = r'''
import 'package:flutter/material.dart';

void main() => runApp(const MaterialApp(home: Home()));

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final name = TextEditingController();
  int count = 0;
  String greeting = '';

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
        FilledButton(onPressed: () => setState(() => count++), child: const Text('Add')),
        FilledButton(
          onPressed: () => setState(() => greeting = 'Hello ${name.text}, count $count'),
          child: const Text('Greet'),
        ),
        Text(greeting),
      ],
    ),
  );
}
''';
