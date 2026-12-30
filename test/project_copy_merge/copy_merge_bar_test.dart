import 'dart:async';

import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/widget/compact_button.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/project_copy_merge/models/copy_merge.dart';
import 'package:flutter_code_agent/project_copy_merge/widgets/copy_merge_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_project_copy_merge_repository.dart';
import '../support/test_app.dart';

void main() {
  const two = CopyMerge(
    branch: 'flarness/cart',
    into: 'main',
    head: 'b',
    intoHead: 'a',
    subjects: <String>['second', 'first'],
    count: 2,
  );

  late MemoryProjectCopyMergeRepository repository;
  late ValueNotifier<GitChanges> changes;
  late List<String> merged;
  late List<String> drafts;

  // Another object each time, as git gives them.
  GitChanges read() =>
      GitChanges(root: '/c', files: List<GitFile>.empty(), branch: 'flarness/cart', head: 'b');

  setUp(() {
    repository = MemoryProjectCopyMergeRepository(next: two);
    changes = ValueNotifier<GitChanges>(read());
    merged = <String>[];
    drafts = <String>[];
  });

  Future<void> pump(WidgetTester tester) async {
    useDesktopView(tester);
    await tester.pumpWidget(
      testApp(
        ValueListenableBuilder<GitChanges>(
          valueListenable: changes,
          builder: (context, value, _) =>
              CopyMergeBar(copyId: 7, changes: value, onMerged: merged.add, onAskAgent: drafts.add),
        ),
        dependencies: testDependencies(projectCopyMergeRepository: repository),
      ),
    );
    await tester.pumpAndSettle();
  }

  final bar = find.widgetWithText(CompactButton, 'Merge into main');
  final confirm = find.widgetWithText(FilledButton, 'Merge into main');

  Future<void> open(WidgetTester tester) async {
    await pump(tester);
    await tester.tap(bar);
    await tester.pumpAndSettle();
  }

  testWidgets('names both branches and the commits, asks, then merges', (tester) async {
    await pump(tester);
    expect(find.text('flarness/cart  →  main  ·  2 commits', findRichText: true), findsOneWidget);

    await tester.tap(bar);
    await tester.pumpAndSettle();
    expect(find.text('Merge into main?'), findsOneWidget);
    expect(find.text('second'), findsOneWidget);
    expect(repository.merges, isEmpty);

    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(repository.merges, <(int, CopyMerge)>[(7, two)]);
    expect(merged, <String>['main']);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('looks again each time the repository was read', (tester) async {
    await pump(tester);
    repository.next = const CopyMerge(
      branch: 'flarness/cart',
      into: 'main',
      head: 'b',
      intoHead: 'b',
      uncommitted: 1,
    );
    changes.value = read();
    await tester.pumpAndSettle();
    expect(tester.widget<CompactButton>(bar).onPressed, isNull);
    expect(find.byTooltip('Commit the files first: only commits are merged'), findsOneWidget);
  });

  testWidgets('uncommitted files of the copy come first', (tester) async {
    repository.next = const CopyMerge(
      branch: 'flarness/cart',
      into: 'main',
      head: 'b',
      intoHead: 'a',
      count: 1,
      uncommitted: 3,
    );
    await open(tester);
    expect(
      find.text('3 files of the copy are not committed. Commit first: only commits are merged.'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
  });

  testWidgets('a conflict names the files and goes to the agent as a draft', (tester) async {
    repository.next = const CopyMerge(
      branch: 'flarness/cart',
      into: 'main',
      head: 'b',
      intoHead: 'a',
      count: 1,
      conflicts: <String>['lib/a.dart', 'lib/b.dart'],
    );
    await open(tester);
    expect(find.text('lib/a.dart\nlib/b.dart'), findsOneWidget);
    expect(confirm, findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Ask the agent'));
    await tester.pumpAndSettle();
    expect(drafts.single, startsWith('Merge `main` into this branch and resolve the conflicts.'));
    expect(drafts.single, contains('- `lib/b.dart`'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(merged, isEmpty);
  });

  testWidgets('files of the project in the way are named', (tester) async {
    repository.next = const CopyMerge(
      branch: 'flarness/cart',
      into: 'main',
      head: 'b',
      intoHead: 'a',
      count: 1,
      inTheWay: <String>['lib/a.dart'],
    );
    await open(tester);
    expect(find.text('lib/a.dart'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
  });

  testWidgets('what has changed since is shown before anything is merged', (tester) async {
    await open(tester);
    repository
      ..error = const BranchMovedException()
      ..next = const CopyMerge(
        branch: 'flarness/cart',
        into: 'main',
        head: 'c',
        intoHead: 'a',
        subjects: <String>['third', 'second', 'first'],
        count: 3,
      );
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('third'), findsOneWidget);
    expect(
      find.text('Something has changed since this list was made. This is how it is now.'),
      findsOneWidget,
    );
    expect(repository.merges, isEmpty);

    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(repository.merges.single.$2.head, 'c');
  });

  testWidgets('a working agent and a hook are told, and the dialog stays', (tester) async {
    await open(tester);
    repository.error = const FilesInUseException();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(
      find.text('An agent is working in this project. Stop it or wait until it is done.'),
      findsOneWidget,
    );

    repository.error = const GitFailedException('no such ticket');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('no such ticket'), findsOneWidget);
    expect(merged, isEmpty);
  });

  testWidgets('a running merge can be stopped', (tester) async {
    await open(tester);
    repository.gate = Completer<void>().future;
    await tester.tap(confirm);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(repository.merges, isEmpty);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
  });

  testWidgets('says when git cannot tell', (tester) async {
    repository.lookError = const GitFailedException('unknown option');
    await pump(tester);
    expect(find.text('unknown option'), findsOneWidget);
    expect(bar, findsNothing);
  });
}
