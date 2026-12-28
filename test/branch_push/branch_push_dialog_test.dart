import 'dart:async';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/branch_push/widgets/branch_push_dialog.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_branch_push_repository.dart';
import '../support/test_app.dart';

void main() {
  late MemoryBranchPushRepository repository;
  bool? pushed;

  setUp(() {
    repository = MemoryBranchPushRepository();
    pushed = null;
  });

  Future<void> open(
    WidgetTester tester, {
    String branch = 'feature',
    bool isPublished = false,
  }) async {
    useDesktopView(tester);
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => pushed = await BranchPushDialog.show(
              context,
              GitChanges(
                root: '/p',
                files: const <GitFile>[],
                head: 'a1b2c3d',
                branch: branch,
                mainBranch: 'main',
                isPublished: isPublished,
                remote: GitRemote.parse('origin', 'https://me:pw@github.com/a/b.git'),
                unpushed: const <String>['second', 'first'],
                unpushedCount: 60,
              ),
            ),
            child: const Text('open'),
          ),
        ),
        dependencies: testDependencies(branchPushRepository: repository),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the branch, the remote and the commits, then pushes', (tester) async {
    await open(tester);
    expect(find.text('feature'), findsOneWidget);
    expect(find.text('github.com/a/b'), findsOneWidget);
    expect(find.text('60 commits'), findsOneWidget);
    expect(find.text('second'), findsOneWidget);
    expect(find.text('and 58 more'), findsOneWidget);
    expect(find.text('The remote does not have this branch yet.'), findsOneWidget);
    expect(repository.pushes, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Push'));
    await tester.pumpAndSettle();
    expect(repository.pushes, <String>['/p origin feature']);
    expect(pushed, isTrue);
  });

  testWidgets('says that it is the main branch', (tester) async {
    await open(tester, branch: 'main', isPublished: true);
    expect(find.text('This is the main branch.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.pushes, isEmpty);
    expect(pushed, isFalse);
  });

  testWidgets('a rejected push shows why and can be tried again', (tester) async {
    repository.error = const GitFailedException('! [rejected] fetch first');
    await open(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Push'));
    await tester.pumpAndSettle();
    expect(find.text('! [rejected] fetch first'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Push'));
    await tester.pumpAndSettle();
    expect(pushed, isTrue);
  });

  testWidgets('Cancel stops a running push and keeps the dialog', (tester) async {
    repository.gate = Completer<void>().future;
    await open(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Push'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(BranchPushDialog), findsOneWidget);
    expect(repository.pushes, isEmpty);
  });
}
