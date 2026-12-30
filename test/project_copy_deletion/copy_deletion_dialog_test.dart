import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/initialization/models/dependencies.dart';
import 'package:flutter_code_agent/project_copy_deletion/models/copy_contents.dart';
import 'package:flutter_code_agent/project_copy_deletion/widgets/copy_deletion_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_project_copy_deletion_repository.dart';
import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Dependencies dependencies;
  late MemoryProjectCopyDeletionRepository repository;
  late int project;
  late int copy;
  bool? deleted;

  Future<void> open(WidgetTester tester, {CopyContents? contents, bool isProject = false}) async {
    useDesktopView(tester);
    deleted = null;
    dependencies = testDependencies();
    repository = dependencies.projectCopyDeletionRepository as MemoryProjectCopyDeletionRepository;
    await tester.runAsync(() async {
      final projects = dependencies.database.projectsTable;
      project = await dependencies.database
          .into(projects)
          .insert(ProjectsTableCompanion.insert(path: '/p', name: 'p'));
      copy = await dependencies.database
          .into(projects)
          .insert(
            ProjectsTableCompanion.insert(path: '/c', name: 'p', parentId: Value<int?>(project)),
          );
    });
    if (contents != null) repository.contents[copy] = contents;
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => deleted = await CopyDeletionDialog.show(
              context,
              projectId: isProject ? project : copy,
              question: 'Delete it?',
              action: 'Delete',
              isProject: isProject,
            ),
            child: const Text('open'),
          ),
        ),
        dependencies: dependencies,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder button(String label) => find.widgetWithText(FilledButton, label);

  testWidgets('a copy with nothing of its own: the usual question', (tester) async {
    await open(tester);
    expect(find.text('Delete it?'), findsOneWidget);
    expect(find.textContaining('flarness/x'), findsNothing);

    await tester.tap(button('Delete'));
    await tester.pumpAndSettle();

    expect(repository.deletions, <int>[copy]);
    expect(deleted, isTrue);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('names the files that are lost and the branch that stays', (tester) async {
    await open(
      tester,
      contents: const CopyContents(
        branch: 'flarness/cart',
        head: 'a',
        uncommitted: 3,
        ownCommits: 2,
        chats: 1,
      ),
    );
    expect(
      find.text('flarness/cart: 3 uncommitted files are deleted with the copy.'),
      findsOneWidget,
    );
    expect(
      find.text('flarness/cart: 2 commits are nowhere else. The branch stays in the repository.'),
      findsOneWidget,
    );
    expect(button('Delete with the changes'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(deleted, isFalse);
    expect(repository.deletions, isEmpty);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('new work is shown, and asked about again', (tester) async {
    await open(tester);
    repository
      ..error = const CopyChangedException()
      ..contents[copy] = const CopyContents(branch: 'flarness/cart', uncommitted: 1, chats: 1);

    await tester.tap(button('Delete'));
    await tester.pumpAndSettle();

    expect(repository.deletions, isEmpty);
    expect(
      find.text('Something has changed since you were asked. This is how it is now.'),
      findsOneWidget,
    );
    await tester.tap(button('Delete with the changes'));
    await tester.pumpAndSettle();
    expect(deleted, isTrue);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a working agent keeps it', (tester) async {
    await open(tester);
    repository.error = const FilesInUseException();

    await tester.tap(button('Delete'));
    await tester.pumpAndSettle();

    expect(
      find.text('An agent is working in this project. Stop it or wait until it is done.'),
      findsOneWidget,
    );
    expect(button('Delete'), findsOneWidget);
    expect(deleted, isNull);
    await disposeTestApp(tester, dependencies);
  });

  testWidgets('a project tells how many copies go', (tester) async {
    await open(tester, isProject: true);
    expect(find.text('Its copy is deleted from the disk.'), findsOneWidget);

    await tester.tap(button('Delete'));
    await tester.pumpAndSettle();

    expect(repository.deletions, <int>[project]);
    await disposeTestApp(tester, dependencies);
  });
}
