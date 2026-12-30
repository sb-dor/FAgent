import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/project_copy/models/project_copy_exception.dart';
import 'package:flutter_code_agent/project_copy_deletion/models/copy_contents.dart';
import 'package:flutter_code_agent/project_copy_merge/models/copy_merge.dart';
import 'package:flutter_code_agent/project_copy_merge/widgets/copy_merge_bar.dart';
import 'package:flutter_code_agent/prompt_sending/widgets/prompt_composer.dart';
import 'package:flutter_code_agent/sessions/models/chat_session.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_config_widget.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_sidebar.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_title_bar.dart';
import 'package:flutter_code_agent/workspace/widgets/workspace_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_code_files_repository.dart';
import '../support/memory_git_changes_repository.dart';
import '../support/memory_project_copy_deletion_repository.dart';
import '../support/memory_project_copy_merge_repository.dart';
import '../support/memory_project_copy_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Dependencies dependencies;
  late MemoryProjectCopyRepository copies;
  late MemoryProjectCopyMergeRepository merges;
  late MemoryGitChangesRepository git;
  late AppDatabase database;
  late int project;
  late int chat;

  setUp(() {
    copies = MemoryProjectCopyRepository();
    merges = MemoryProjectCopyMergeRepository();
    git = MemoryGitChangesRepository(
      next: const GitChanges(
        root: '/p',
        files: <GitFile>[GitFile(path: 'a.dart', status: ' M')],
        head: 'abc',
        branch: 'main',
      ),
    );
    dependencies = testDependencies(
      projectCopyRepository: copies,
      projectCopyMergeRepository: merges,
      gitChangesRepository: git,
      codeFilesRepository: MemoryCodeFilesRepository(files: const <String, String>{}),
    );
    database = dependencies.database;
  });

  Future<int> addCopy() => database
      .into(database.projectsTable)
      .insert(
        ProjectsTableCompanion.insert(
          path: '/copies/alpha-1/1',
          name: 'alpha',
          parentId: Value<int?>(project),
          branch: const Value<String?>('flarness/chat-1'),
          baseCommit: const Value<String?>('abc'),
        ),
      );

  Future<void> move(int chat, int to) => (database.update(
    database.sessionsTable,
  )..where((row) => row.id.equals(chat))).write(SessionsTableCompanion(projectId: Value<int>(to)));

  Future<int> addChat(int projectId, String title, {DateTime? at}) => database
      .into(database.sessionsTable)
      .insert(
        SessionsTableCompanion.insert(
          projectId: projectId,
          agentId: 'claude',
          title: Value<String>(title),
          updatedAt: at == null ? const Value<DateTime>.absent() : Value<DateTime>(at),
        ),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Changes the database under the open window: not in `runAsync`, where its own queries stand.
  Future<void> change(WidgetTester tester, Future<void> Function() action) async {
    final done = action();
    await settle(tester);
    await done;
  }

  Future<WorkspaceConfigWidgetState> pump(WidgetTester tester) async {
    useDesktopView(tester);
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      project = await database
          .into(database.projectsTable)
          .insert(
            ProjectsTableCompanion.insert(
              path: '/p',
              name: 'alpha',
              trustedAt: Value<DateTime?>(DateTime(2026)),
            ),
          );
      chat = await addChat(project, '');
    });
    await tester.pumpWidget(
      testApp(const WorkspaceConfigWidget(), dependencies: dependencies, withSettings: true),
    );
    await settle(tester);
    final workspace = WorkspaceConfigInhWidget.of(tester.element(find.byType(WorkspaceWidget)))
      ..openChat(project, chat);
    await settle(tester);
    return workspace;
  }

  final composer = find.descendant(
    of: find.byType(PromptComposer),
    matching: find.byType(TextField),
  );

  Future<void> choose(WidgetTester tester, {required String from, required String to}) async {
    await tester.tap(find.text(from));
    await tester.pumpAndSettle();
    await tester.tap(find.text(to).last);
    await tester.pump(const Duration(milliseconds: 400));
  }

  ChatConfigWidgetState chatState(WidgetTester tester) =>
      tester.state<ChatConfigWidgetState>(find.byType(ChatConfigWidget));

  testWidgets('the chat moves into the copy with what was typed, and back', (tester) async {
    final workspace = await pump(tester);
    late int copy;
    final making = Completer<MadeCopyResult>();
    copies.makes[chat] = () async {
      final made = await making.future;
      copy = await addCopy();
      await move(chat, copy);
      return (projectId: copy, warning: made.warning);
    };
    await tester.enterText(composer, 'Fix the cart');

    await tester.tap(find.text('In the project'));
    await tester.pumpAndSettle();
    expect(
      find.text('A branch from main, in another folder\n1 uncommitted file stays in the project'),
      findsOneWidget,
    );
    await tester.tap(find.text('In its own copy'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Making the copy…'), findsOneWidget);

    // Nothing is sent to an agent in the wrong folder.
    await change(tester, chatState(tester).send);
    expect(find.text('Fix the cart'), findsOneWidget);

    making.complete((warning: 'no version of foo'));
    await settle(tester);
    expect(workspace.dataController.projectId, copy);
    expect(workspace.dataController.sessionId, chat);
    expect(workspace.selectedProject?.path, '/copies/alpha-1/1');
    expect(find.text('Fix the cart'), findsOneWidget);
    expect(find.text('In its own copy'), findsOneWidget);
    expect(find.text('no version of foo'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    expect(find.text('no version of foo'), findsNothing);

    copies.onLeave = (_) async {
      await move(chat, project);
      await (database.delete(database.projectsTable)..where((row) => row.id.equals(copy))).go();
    };
    await choose(tester, from: 'In its own copy', to: 'In the project');
    await settle(tester);
    expect(workspace.dataController.projectId, project);
    expect(workspace.dataController.sessionId, chat);
    expect(dependencies.codeViews.existing(copy), isNull);
    expect(find.text('Fix the cart'), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a failure says why, and the chat stays', (tester) async {
    final workspace = await pump(tester);
    copies.makes[chat] = () async => throw const NoCopyException(NoCopyReason.noCommit);

    await choose(tester, from: 'In the project', to: 'In its own copy');
    await settle(tester);

    expect(find.text('The project has no commit yet'), findsOneWidget);
    expect(workspace.dataController.projectId, project);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the copy is grey outside git', (tester) async {
    git.next = null;
    await pump(tester);

    await tester.tap(find.text('In the project'));
    await tester.pumpAndSettle();

    expect(find.text('The project is not in a git repository'), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the first message names the branch before it is sent', (tester) async {
    final workspace = await pump(tester);
    late int copy;
    await change(tester, () async {
      copy = await addCopy();
      await move(chat, copy);
    });
    await settle(tester);
    expect(workspace.dataController.projectId, copy);

    await tester.enterText(composer, 'Fix the cart');
    await change(tester, chatState(tester).send);
    await settle(tester);

    expect(copies.calls, <String>['name $copy Fix the cart']);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a chat in the project names nothing', (tester) async {
    await pump(tester);

    await tester.enterText(composer, 'Fix the cart');
    await change(tester, chatState(tester).send);
    await settle(tester);

    expect(copies.calls, isEmpty);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets("a copy's chat is in the group of its project; the title has the branch", (
    tester,
  ) async {
    final workspace = await pump(tester);
    late int inCopy;
    git.next = const GitChanges(
      root: '/copies/alpha-1/1',
      files: <GitFile>[],
      head: 'abc',
      branch: 'renamed-by-agent',
    );
    await change(tester, () async {
      final copy = await addCopy();
      inCopy = await addChat(copy, 'cart chat', at: DateTime(2027));
    });
    await settle(tester);

    final sidebar = find.byType(WorkspaceSidebar);
    expect(find.descendant(of: sidebar, matching: find.text('alpha')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(ValueKey<String>('chat-$inCopy')),
        matching: find.byIcon(Icons.call_split),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(ValueKey<String>('chat-$chat')),
        matching: find.byIcon(Icons.call_split),
      ),
      findsNothing,
    );

    await tester.tap(find.descendant(of: sidebar, matching: find.text('cart chat')));
    await settle(tester);
    expect(
      find.descendant(
        of: find.byType(WorkspaceTitleBar),
        matching: find.text('cart chat · alpha · renamed-by-agent'),
      ),
      findsOneWidget,
    );

    // A new chat starts in the project.
    expect(workspace.newChatProjectId, project);
    workspace.createChat();
    await settle(tester);
    expect(workspace.dataController.projectId, project);
    expect(workspace.dataController.sessionId, isNot(anyOf(inCopy, chat, isNull)));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('Changes of a copy has the way back into the project, and a merge reads git again', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(CopyMergeBar), findsNothing);
    merges.next = const CopyMerge(
      branch: 'flarness/chat-1',
      into: 'main',
      head: 'b',
      intoHead: 'a',
      subjects: <String>['cart'],
      count: 1,
    );
    late int copy;
    await change(tester, () async {
      copy = await addCopy();
      await move(chat, copy);
    });
    await settle(tester);

    await tester.tap(find.widgetWithText(CompactButton, 'Merge into main'));
    await settle(tester);
    final before = git.folders.length;
    await tester.tap(find.widgetWithText(FilledButton, 'Merge into main'));
    await settle(tester);

    expect(merges.merges.single.$1, copy);
    expect(git.folders.length, before + 1);
    expect(find.text('Merged into main'), findsOneWidget);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the last chat of a copy takes it along, another one does not', (tester) async {
    final workspace = await pump(tester);
    late int copy;
    late int second;
    await change(tester, () async {
      copy = await addCopy();
      await move(chat, copy);
      second = await addChat(copy, 'second');
    });
    await settle(tester);
    final deletion =
        dependencies.projectCopyDeletionRepository as MemoryProjectCopyDeletionRepository;
    deletion.contents[copy] = const CopyContents(branch: 'flarness/cart', uncommitted: 2, chats: 1);

    workspace.openChat(copy, second);
    await settle(tester);
    workspace.deleteOpenChat().ignore();
    await tester.pumpAndSettle();
    expect(find.textContaining('uncommitted'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settle(tester);
    expect(deletion.deletions, isEmpty);

    workspace.openChat(copy, chat);
    await settle(tester);
    workspace.deleteOpenChat().ignore();
    await tester.pumpAndSettle();
    expect(
      find.text('flarness/cart: 2 uncommitted files are deleted with the copy.'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Delete with the changes'));
    await settle(tester);

    expect(deletion.deletions, <int>[copy]);
    expect(workspace.dataController.projectId, project);
    expect(workspace.dataController.sessionId, isNull);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('removing the project asks about its copies, then forgets it', (tester) async {
    final workspace = await pump(tester);
    await change(tester, () async => move(chat, await addCopy()));
    await settle(tester);

    workspace.removeProject(workspace.projectsController.find(project)!).ignore();
    await tester.pumpAndSettle();
    expect(find.text('Its copy is deleted from the disk.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await settle(tester);

    expect(workspace.projectsController.find(project), isNull);
    expect(workspace.dataController.projectId, isNull);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a chat whose copy is gone can be read or deleted', (tester) async {
    final workspace = await pump(tester);
    git.next = null;
    await change(tester, () async => move(chat, await addCopy()));
    await settle(tester);

    expect(find.text('The copy is gone'), findsOneWidget);
    expect(composer, findsNothing);
    expect(workspace.copyBranch, 'flarness/chat-1');

    await tester.tap(find.widgetWithText(CompactButton, 'Delete the chat'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Delete'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a fork of a chat works in the same copy', (tester) async {
    final workspace = await pump(tester);
    late int copy;
    await change(tester, () async {
      copy = await addCopy();
      await move(chat, copy);
    });
    await settle(tester);

    workspace.forkChat(
      ChatSession(
        id: chat,
        projectId: copy,
        agentId: 'claude',
        title: 'cart',
        updatedAt: DateTime(2026),
      ),
    );
    await settle(tester);

    expect(workspace.dataController.projectId, copy);
    expect(workspace.dataController.sessionId, isNot(chat));
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('the name of the project opens its newest chat, also one in a copy', (tester) async {
    final workspace = await pump(tester);
    late int inCopy;
    late int copy;
    await change(tester, () async {
      copy = await addCopy();
      inCopy = await addChat(copy, 'cart chat', at: DateTime(2027));
      await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/q', name: 'beta'));
    });
    await settle(tester);
    await tester.tap(find.text('beta'));
    await settle(tester);

    await tester.tap(find.text('alpha'));
    await settle(tester);

    expect(workspace.dataController.sessionId, inCopy);
    expect(workspace.dataController.projectId, copy);
    await disposeTestApp(tester, dependencies);
  });
}

/// What `flutter pub get` said.
typedef MadeCopyResult = ({String? warning});
