import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/chat/models/chat_handle.dart';
import 'package:flutter_code_agent/chat/models/chat_item.dart';
import 'package:flutter_code_agent/chat/models/chat_view.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_data_controller.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_branch_push_repository.dart';
import '../support/memory_commit_repository.dart';
import '../support/memory_git_changes_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  const changes = GitChanges(
    root: '/p',
    branch: 'main',
    files: <GitFile>[
      GitFile(path: '.env', status: '??'),
      GitFile(path: 'lib/a.dart', status: ' M'),
      GitFile(path: 'lib/mine.dart', status: ' M'),
    ],
  );

  late MemoryGitChangesRepository git;
  late MemoryCommitRepository commits;
  late MemoryBranchPushRepository pushes;
  late Dependencies dependencies;
  late WorkspaceConfigWidgetState state;
  late List<int> chats;
  late List<String> drafts;

  setUp(() {
    git = MemoryGitChangesRepository(next: changes);
    commits = MemoryCommitRepository();
    pushes = MemoryBranchPushRepository();
    dependencies = testDependencies(
      gitChangesRepository: git,
      commitRepository: commits,
      branchPushRepository: pushes,
    );
    drafts = <String>[];
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  void publish(int chat, {SessionStatus status = SessionStatus.idle}) =>
      state.dataController.publishChatHandle(
        ChatHandle(
          sessionId: chat,
          view: ChatView(
            sessionId: chat,
            agentId: 'claude',
            status: status,
            items: const <ChatItem>[
              TurnFilesItem(
                1,
                root: '/p',
                files: <TurnFile>[
                  TurnFile(path: 'lib/a.dart', status: ' M'),
                  TurnFile(path: '.env', status: '??'),
                ],
              ),
            ],
          ),
          insertDraft: drafts.add,
          focusComposer: () {},
        ),
      );

  Future<void> openChat(WidgetTester tester, int index) async {
    await tester.tap(find.text('Chat $index').first);
    await settle(tester);
    publish(chats[index]);
    await settle(tester);
  }

  Future<void> pump(WidgetTester tester, {Size size = const Size(1280, 800)}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    chats = (await tester.runAsync(() async {
      final database = dependencies.database;
      final project = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/p', name: 'p'));
      return <int>[
        for (var i = 0; i < 2; i++)
          await database
              .into(database.sessionsTable)
              .insert(
                SessionsTableCompanion.insert(
                  projectId: project,
                  agentId: 'claude',
                  title: Value<String>('Chat $i'),
                ),
              ),
      ];
    }))!;
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);
    await tester.pumpAndSettle();
    state = WorkspaceConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget)));
    await openChat(tester, 0);
  }

  Finder field() => find.widgetWithText(TextField, 'Commit message');
  Finder button(String label) => find.widgetWithText(CompactButton, label);
  bool enabled(WidgetTester tester, String label) =>
      tester.widget<CompactButton>(button(label)).onPressed != null;
  Finder box(String path) =>
      find.byWidgetPredicate((widget) => widget is Checkbox && widget.semanticLabel == path);
  bool checked(WidgetTester tester, String path) => tester.widget<Checkbox>(box(path)).value!;

  testWidgets('the files of the chat are selected, others and secrets are not', (tester) async {
    await pump(tester);
    expect(checked(tester, '/p/lib/a.dart'), isTrue);
    expect(checked(tester, '/p/.env'), isFalse);
    expect(checked(tester, '/p/lib/mine.dart'), isFalse);
    expect(find.text('Not changed in this chat'), findsOneWidget);
    expect(find.byIcon(Icons.key), findsOneWidget);
    expect(enabled(tester, 'Commit 1 file'), isFalse);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('commits what is selected, then starts over', (tester) async {
    await pump(tester);
    await tester.tap(box('/p/lib/mine.dart'));
    await tester.enterText(field(), ' fix: both\n');
    await tester.pump();
    git.next = const GitChanges(
      root: '/p',
      branch: 'main',
      files: <GitFile>[GitFile(path: '.env', status: '??')],
    );
    await tester.tap(button('Commit 2 files'));
    await settle(tester);

    expect(commits.commits.single.files, <String>['lib/a.dart', 'lib/mine.dart']);
    expect(commits.commits.single.message, 'fix: both');
    expect(commits.commits.single.root, '/p');
    expect(find.text('Committed a1b2c3d'), findsOneWidget);
    expect(tester.widget<TextField>(field()).controller!.text, isEmpty);
    // The committed file of the chat stays in the list, without a checkbox.
    expect(box('/p/lib/a.dart'), findsNothing);
    expect(find.byTooltip('Nothing to commit'), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a selected secret gives a warning', (tester) async {
    await pump(tester);
    await tester.tap(box('/p/.env'));
    await tester.pump();
    expect(find.text('These files may hold passwords or keys: .env'), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('⌘↵ in the message commits', (tester) async {
    await pump(tester);
    await tester.enterText(field(), 'fix');
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await settle(tester);
    expect(commits.commits, hasLength(1));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the output of a failed hook is shown, and the message stays', (tester) async {
    await pump(tester);
    commits.error = const GitFailedException('lint: 2 problems\nfix them');
    await tester.enterText(field(), 'fix');
    await tester.pump();
    await tester.tap(button('Commit 1 file'));
    await settle(tester);
    expect(find.text('lint: 2 problems\nfix them'), findsOneWidget);
    expect(tester.widget<TextField>(field()).controller!.text, 'fix');

    // It belongs to this chat only.
    await openChat(tester, 1);
    expect(find.text('lint: 2 problems\nfix them'), findsNothing);
    expect(tester.widget<TextField>(field()).controller!.text, isEmpty);
    await openChat(tester, 0);
    expect(find.text('lint: 2 problems\nfix them'), findsOneWidget);
    expect(tester.widget<TextField>(field()).controller!.text, 'fix');
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a running commit survives another tab and can be stopped', (tester) async {
    await pump(tester);
    commits.gate = Completer<void>().future;
    await tester.enterText(field(), 'fix');
    await tester.pump();
    await tester.tap(button('Commit 1 file'));
    await settle(tester);
    expect(enabled(tester, 'Committing…'), isFalse);
    expect(tester.widget<Checkbox>(box('/p/lib/a.dart')).onChanged, isNull);

    state.dataController.selectPaneTab(RightPaneTab.plan);
    await tester.pump();
    state.dataController.selectPaneTab(RightPaneTab.changes);
    await tester.pump();
    expect(button('Committing…'), findsOneWidget);
    final before = git.folders.length;
    await tester.tap(button('Cancel'));
    await settle(tester);
    expect(enabled(tester, 'Commit 1 file'), isTrue);
    expect(commits.commits, isEmpty);
    // A hook may have changed files.
    expect(git.folders.length, before + 1);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the agent is asked with a draft', (tester) async {
    await pump(tester);
    await tester.tap(button('Ask the agent'));
    expect(drafts.single, contains('- `lib/a.dart`'));
    expect(drafts.single, isNot(contains('.env')));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the list follows a turn that ends', (tester) async {
    await pump(tester);
    publish(chats[0], status: SessionStatus.running);
    await settle(tester);
    final before = git.folders.length;
    publish(chats[0]);
    await settle(tester);
    expect(git.folders.length, before + 1);
    await disposeTestApp(tester, dependencies);
  });

  final origin = GitRemote.parse('origin', 'https://github.com/a/b.git');
  GitChanges ahead({List<GitFile> files = const <GitFile>[]}) => GitChanges(
    root: '/p',
    files: files,
    head: 'a1b2c3d',
    branch: 'feature',
    mainBranch: 'main',
    remote: origin,
    target: origin,
    unpushed: const <String>['fix'],
    unpushedCount: 1,
    proposedCount: 1,
  );

  testWidgets('with everything committed there is still the push', (tester) async {
    git.next = ahead();
    await pump(tester);
    expect(field(), findsNothing);
    expect(find.text('feature  →  github.com/a/b'), findsOneWidget);
    await tester.tap(button('Push · 1'));
    await settle(tester);
    final before = git.folders.length;
    await tester.tap(find.widgetWithText(FilledButton, 'Push'));
    await settle(tester);
    expect(pushes.pushes, <String>['/p origin feature']);
    expect(git.folders.length, before + 1);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the repository is read again after the pull request dialog', (tester) async {
    git.next = ahead();
    await pump(tester);
    await tester.tap(button('Create pull request'));
    await settle(tester);
    final before = git.folders.length;
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await settle(tester);
    expect(git.folders.length, before + 1);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('nothing is pushed while a commit runs', (tester) async {
    git.next = ahead(files: changes.files);
    await pump(tester);
    commits.gate = Completer<void>().future;
    await tester.enterText(field(), 'fix');
    await tester.pump();
    await tester.tap(button('Commit 1 file'));
    await settle(tester);
    expect(enabled(tester, 'Push · 1'), isFalse);
    expect(enabled(tester, 'Create pull request'), isFalse);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('without a remote there is no push', (tester) async {
    await pump(tester);
    expect(find.text('main  →  no remote'), findsOneWidget);
    expect(button('Push'), findsNothing);
    expect(button('Create pull request'), findsNothing);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a failure of git is told and can be tried again', (tester) async {
    git.error = const GitFailedException('fatal: index file corrupt');
    await pump(tester);
    expect(find.text('fatal: index file corrupt'), findsOneWidget);
    git.error = null;
    await tester.tap(button('Refresh'));
    await settle(tester);
    expect(find.text('fatal: index file corrupt'), findsNothing);
    expect(field(), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('outside git there is nothing to commit', (tester) async {
    git.next = null;
    await pump(tester);
    expect(find.byType(Checkbox), findsNothing);
    expect(field(), findsNothing);
    await disposeTestApp(tester, dependencies);
  });

  for (final size in const <Size>[Size(900, 600), Size(900, 420)]) {
    testWidgets('$size does not overflow with an error', (tester) async {
      await pump(tester, size: size);
      commits.error = GitFailedException(
        List<String>.filled(60, 'a long line of a hook').join('\n'),
      );
      state.openChange('/p/lib/a.dart');
      await settle(tester);
      await tester.enterText(field(), 'a\nb\nc\nd\ne\nf');
      await tester.pump();
      state.gitLink.commit(
        state.gitLink.drafts.of(projectId: 1, sessionId: chats[0]),
        root: '/p',
        projectId: 1,
        files: changes.files,
      );
      await settle(tester);
      expect(find.textContaining('a long line of a hook'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeTestApp(tester, dependencies);
    });
  }
}
