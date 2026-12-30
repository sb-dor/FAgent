import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/agent_sessions/models/agent_session_list.dart';
import 'package:flutter_code_agent/agent_sessions/widgets/session_continuation_dialog.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_agent_sessions_repository.dart';
import '../support/memory_agents_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final list = AgentSessionList(
    sessions: <ListedSession>[
      (
        agentId: 'claude',
        session: AgentSession(id: 'a', title: 'Fix the cart', updatedAt: DateTime(2026, 12, 30)),
      ),
      (agentId: 'claude', session: const AgentSession(id: 'b')),
    ],
    failures: const <String, Object>{'codex': AgentBusyException()},
  );

  late Dependencies dependencies;
  late MemoryAgentSessionsRepository repository;
  late int project;
  int? chosen;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> open(WidgetTester tester, AgentSessionList list) async {
    chosen = null;
    dependencies = testDependencies(agentSessions: list);
    repository = dependencies.agentSessionsRepository as MemoryAgentSessionsRepository;
    project = (await tester.runAsync(
      () => dependencies.database
          .into(dependencies.database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/p', name: 'p')),
    ))!;
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen = await SessionContinuationDialog.show(
              context,
              projectId: project,
              agents: const [memoryClaudeAgent, memoryCodexAgent],
            ),
            child: const Text('open'),
          ),
        ),
        dependencies: dependencies,
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  testWidgets('names the sessions with their agent, and an agent that failed', (tester) async {
    await open(tester, list);
    expect(repository.asked.single.$2, <String>['claude', 'codex']);
    expect(find.text('Fix the cart'), findsOneWidget);
    expect(find.text('Session without a title'), findsOneWidget);
    expect(find.textContaining('Claude Code · '), findsOneWidget);
    expect(find.textContaining('Codex: '), findsOneWidget);
    expect(find.textContaining('Close a session there'), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a choice gives the new chat', (tester) async {
    await open(tester, list);
    await tester.tap(find.text('Fix the cart'));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(find.byType(SessionContinuationDialog), findsNothing);
    final row = (await tester.runAsync(
      () => dependencies.database.select(dependencies.database.sessionsTable).getSingle(),
    ))!;
    expect((chosen, row.acpSessionId), (row.id, 'a'));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('waits for the agent and tells its failure', (tester) async {
    await open(tester, list);
    final gate = Completer<void>();
    repository
      ..gate = gate.future
      ..error = const AgentBusyException();
    await tester.tap(find.text('Fix the cart'));
    await tester.pump();
    expect(find.text('Opening the session…'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SessionContinuationDialog), findsOneWidget);

    gate.complete();
    await settle(tester);
    expect(find.text('Opening the session…'), findsNothing);
    expect(find.textContaining('still working in this chat'), findsNWidgets(2));
    expect(find.text('Fix the cart'), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('filters by the title', (tester) async {
    await open(tester, list);
    await tester.enterText(find.byType(TextField), 'CART');
    await tester.pump();
    expect(find.text('Fix the cart'), findsOneWidget);
    expect(find.text('Session without a title'), findsNothing);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(find.text('No session matches.'), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('says that there are none', (tester) async {
    await open(tester, const AgentSessionList());
    expect(find.text('The agents keep no other sessions for this folder.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await disposeTestApp(tester, dependencies);
  });
}
