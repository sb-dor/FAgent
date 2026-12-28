import 'package:flutter_code_agent/_core/acp/live_session.dart';
import 'package:flutter_code_agent/_core/acp/session_event.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/chat/widgets/chat_config_widget.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:flutter_code_agent/turn_files/models/snapshot_file.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_plan.dart';
import 'package:flutter_code_agent/turn_restore/models/restore_preview.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_turn_restore_repository.dart';
import '../support/test_app.dart';

void main() {
  testWidgets('the cards of a chat restore and undo, but not while the agent works', (
    tester,
  ) async {
    useDesktopView(tester);
    final repository = MemoryTurnRestoreRepository(
      next: const RestorePreview(
        sessionId: 1,
        root: '/tmp',
        entries: <RestoreEntry>[
          RestoreEntry(
            path: 'a.dart',
            target: null,
            now: SnapshotFile(mode: '100644', hash: '1'),
          ),
        ],
      ),
    );
    final dependencies = testDependencies(turnRestoreRepository: repository);
    addTearDown(dependencies.database.close);
    final database = dependencies.database;
    late final LiveSession live;
    late final int projectId;
    late final int turn;
    late final int restore;
    await tester.runAsync(() async {
      projectId = await database
          .into(database.projectsTable)
          .insert(ProjectsTableCompanion.insert(path: '/tmp', name: 'p'));
      final chat = await database
          .into(database.sessionsTable)
          .insert(SessionsTableCompanion.insert(projectId: projectId, agentId: 'claude'));
      live = await dependencies.agentHub.session(chat);
      turn = (await live.store.addDurable(
        SessionEventOrigin.app,
        SessionEventKind.turnFiles,
        const <String, Object?>{
          'root': '/tmp',
          'before': '1',
          'after': '2',
          'files': <Object?>[
            <String, Object?>{'path': 'a.dart', 'status': '??'},
          ],
        },
      )).seq;
      restore = (await live.store.addDurable(
        SessionEventOrigin.app,
        SessionEventKind.restoredFiles,
        const <String, Object?>{
          'root': '/tmp',
          'files': <Object?>[
            <String, Object?>{'path': 'a.dart', 'status': 'clean', 'before': '100644 1'},
          ],
        },
      )).seq;
    });
    await tester.pumpWidget(
      testApp(
        dependencies: dependencies,
        ChatConfigWidget(
          sessionId: live.id,
          project: Project(id: projectId, path: '/tmp', name: 'p', isFlutter: false),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Restore files to before this message'));
    await tester.pumpAndSettle();
    expect(repository.previews, <(int, int)>[(live.id, turn)]);
    expect(find.text('Restore files?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.restored, isEmpty);

    // Nothing to decide: the files are back without a question.
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(repository.previews.last, (live.id, restore));
    expect(repository.restored, <Set<String>>[
      <String>{'a.dart'},
    ]);

    live.status.value = SessionStatus.running;
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(repository.previews, hasLength(2));

    live.status.value = SessionStatus.idle;
    await disposeTestApp(tester, dependencies);
  });
}
