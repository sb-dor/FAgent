import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/chat/models/chat_handle.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/chat_view.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_git_changes_repository.dart';
import '../support/memory_pull_request_status_repository.dart';
import '../support/test_app.dart';

/// The pull request of the branch in the Changes tab of the whole window.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final origin = GitRemote.parse('origin', 'https://github.com/a/b.git');
  final changes = GitChanges(
    root: '/p',
    files: const <GitFile>[],
    head: 'a1b2c3d',
    branch: 'feature',
    mainBranch: 'main',
    remote: origin,
    target: origin,
    isPublished: true,
    proposedCount: 1,
  );
  PullRequestStatus status(PullRequestState state) => PullRequestStatus(
    number: 12,
    title: 'Cart screen',
    url: Uri.parse('https://github.com/a/b/pull/12'),
    state: state,
    base: 'main',
    checks: const <PullRequestCheck>[
      PullRequestCheck(name: 'test', state: CheckState.failed, jobId: '7'),
    ],
  );

  late MemoryPullRequestStatusRepository requests;
  late Dependencies dependencies;
  late WorkspaceConfigWidgetState state;
  late List<Uri> opened;
  late List<String> drafts;
  late int chatId;
  late int otherId;

  setUp(() {
    opened = <Uri>[];
    drafts = <String>[];
    requests = MemoryPullRequestStatusRepository(
      next: status(PullRequestState.open),
      log: 'Expected: 1',
    );
    dependencies = testDependencies(
      gitChangesRepository: MemoryGitChangesRepository(next: changes),
      pullRequestStatusRepository: requests,
      openUrl: (url) async => opened.add(url),
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  ChatHandle handleOf(int chat, ValueChanged<String> insertDraft) => ChatHandle(
    sessionId: chat,
    view: ChatView(
      sessionId: chat,
      agentId: 'claude',
      status: SessionStatus.idle,
      items: const <ChatItem>[],
    ),
    insertDraft: insertDraft,
    focusComposer: () {},
  );

  Future<void> pump(WidgetTester tester, {bool inCopy = false}) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chat = (await tester.runAsync(() async {
      final database = dependencies.database;
      final project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/p', name: 'p'));
      final home = inCopy
          ? await database
                .into(database.projectsTable)
                .insert(
                  ProjectsTableCompanion.insert(
                    path: '/copies/p-1',
                    name: 'p',
                    parentId: Value<int?>(project),
                  ),
                )
          : project;
      Future<int> add(String title) => database
          .into(database.sessionsTable)
          .insert(
            SessionsTableCompanion.insert(
              projectId: home,
              agentId: 'claude',
              title: Value<String>(title),
            ),
          );
      otherId = await add('Other');
      return add('Chat');
    }))!;
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);
    state = WorkspaceConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget)));
    await tester.tap(find.text('Chat').first);
    await settle(tester);
    chatId = chat;
    state.dataController
      ..publishChatHandle(handleOf(chat, drafts.add))
      ..selectPaneTab(RightPaneTab.changes);
    await settle(tester);
  }

  final create = find.widgetWithText(CompactButton, 'Create pull request');

  testWidgets('the open one is shown in place of the button that creates it', (tester) async {
    await pump(tester);
    expect(create, findsNothing);
    await tester.tap(find.text('#12 Cart screen'));
    await tester.pump();
    expect(opened, <Uri>[Uri.parse('https://github.com/a/b/pull/12')]);

    final before = requests.asked.length;
    await tester.tap(find.byTooltip('Refresh'));
    await settle(tester);
    expect(requests.asked.length, before + 1);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('after a merge the next one can be created', (tester) async {
    requests.next = status(PullRequestState.merged);
    await pump(tester);
    expect(find.text('Merged'), findsOneWidget);
    expect(create, findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  final archive = find.widgetWithText(CompactButton, 'Archive the chat');

  testWidgets('a chat in a copy can be put away once its pull request is merged', (tester) async {
    await pump(tester, inCopy: true);
    expect(archive, findsNothing);

    requests.next = status(PullRequestState.merged);
    await tester.tap(find.byTooltip('Refresh'));
    await settle(tester);
    expect(state.dataController.sessionId, chatId);
    await tester.tap(archive);
    await settle(tester);
    expect(state.dataController.sessionId, isNull);
    final database = dependencies.database;
    final row = await tester.runAsync(
      () =>
          (database.select(database.sessionsTable)..where((s) => s.id.equals(chatId))).getSingle(),
    );
    expect(row!.archivedAt, isNotNull);
    expect(archive, findsNothing);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a chat in the project itself stays: more is done there', (tester) async {
    requests.next = status(PullRequestState.merged);
    await pump(tester);
    expect(find.text('Merged'), findsOneWidget);
    expect(archive, findsNothing);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a failed check goes into the message field, also with another tab open', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Fix with the agent'));
    state.dataController.selectPaneTab(RightPaneTab.plan);
    await settle(tester);
    expect(drafts.single, contains('The check "test" of pull request #12 failed.'));
    expect(drafts.single, contains('Expected: 1'));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('its request waits for the chat it was asked in', (tester) async {
    await pump(tester);
    final others = <String>[];
    final read = Completer<void>();
    requests.logGate = read.future;
    await tester.tap(find.text('Fix with the agent'));
    state.dataController
      ..selectSession(otherId)
      ..publishChatHandle(handleOf(otherId, others.add));
    read.complete();
    await settle(tester);
    expect((drafts.length, others.length), (0, 0));

    state.dataController
      ..selectSession(chatId)
      ..publishChatHandle(handleOf(chatId, drafts.add));
    await settle(tester);
    expect(drafts.single, contains('Expected: 1'));
    state.dataController.publishChatHandle(handleOf(chatId, drafts.add));
    await settle(tester);
    expect((drafts.length, others.length), (1, 0));
    await disposeTestApp(tester, dependencies);
  });
}
