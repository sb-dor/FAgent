import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';
import 'package:flutter_code_agent/pull_request_status/widgets/pull_request_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final page = Uri.parse('https://github.com/a/b/pull/12');
  final failed = PullRequestCheck(
    name: 'test (ubuntu)',
    state: CheckState.failed,
    url: Uri.parse('https://github.com/a/b/actions/runs/1/job/2'),
    jobId: '2',
  );
  final checks = <PullRequestCheck>[
    failed,
    const PullRequestCheck(name: 'build', state: CheckState.running),
    const PullRequestCheck(name: 'analyze', state: CheckState.passed),
    const PullRequestCheck(name: 'format', state: CheckState.passed),
  ];

  late List<Uri> opened;
  late List<PullRequestCheck> fixes;
  setUp(() {
    opened = <Uri>[];
    fixes = <PullRequestCheck>[];
  });

  Future<void> pump(
    WidgetTester tester, {
    PullRequestState state = PullRequestState.open,
    bool isDraft = false,
    bool hasConflicts = false,
    List<PullRequestCheck>? withChecks,
    PullRequestCheck? preparing,
    bool hasChat = true,
  }) => tester.pumpWidget(
    testApp(
      PullRequestCard(
        status: PullRequestStatus(
          number: 12,
          title: 'Cart screen',
          url: page,
          state: state,
          isDraft: isDraft,
          base: 'main',
          hasConflicts: hasConflicts,
          checks: withChecks ?? checks,
        ),
        onOpen: opened.add,
        onFix: hasChat ? fixes.add : null,
        preparing: preparing,
      ),
    ),
  );

  testWidgets('says which one it is and opens its page', (tester) async {
    await pump(tester);
    await tester.tap(find.text('#12 Cart screen'));
    expect(opened, <Uri>[page]);
  });

  testWidgets('a failed check is there at once, the others after a click', (tester) async {
    await pump(tester);
    expect(find.text('test (ubuntu)'), findsOneWidget);
    expect(find.text('analyze'), findsNothing);
    expect(find.byTooltip('1 failed, 1 running, 2 passed'), findsOneWidget);

    await tester.tap(find.byTooltip('All checks'));
    await tester.pump();
    expect(find.text('analyze'), findsOneWidget);
    expect(find.text('build'), findsOneWidget);

    await tester.tap(find.text('test (ubuntu)'));
    expect(opened, <Uri>[failed.url!]);
  });

  testWidgets('a failed check goes to the agent', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Fix with the agent'));
    expect(fixes, <PullRequestCheck>[failed]);

    await pump(tester, preparing: failed);
    expect(find.text('Reading the log…'), findsOneWidget);
    await tester.tap(find.text('Reading the log…'));
    expect(fixes, hasLength(1));

    await pump(tester, hasChat: false);
    expect(find.text('Fix with the agent'), findsNothing);
  });

  testWidgets('a draft and a conflict are said', (tester) async {
    await pump(tester, isDraft: true, hasConflicts: true, withChecks: const <PullRequestCheck>[]);
    expect(find.text('Draft'), findsOneWidget);
    expect(find.text('Has conflicts with main'), findsOneWidget);
    expect(find.byTooltip('All checks'), findsNothing);
  });

  testWidgets('a merged one says only that', (tester) async {
    await pump(tester, state: PullRequestState.merged, hasConflicts: true);
    expect(find.text('Merged'), findsOneWidget);
    expect(find.text('test (ubuntu)'), findsNothing);
    expect(find.text('Has conflicts with main'), findsNothing);

    await pump(tester, state: PullRequestState.closed);
    expect(find.text('Closed'), findsOneWidget);
  });

  testWidgets('fits a narrow pane', (tester) async {
    tester.view
      ..physicalSize = const Size(260, 500)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      isDraft: true,
      withChecks: <PullRequestCheck>[
        PullRequestCheck(name: 'a very long name ' * 6, state: CheckState.failed),
        ...checks,
      ],
    );
    expect(tester.takeException(), isNull);
  });
}
