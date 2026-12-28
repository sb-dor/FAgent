import 'dart:async';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:flutter_code_agent/pull_request/models/pull_request_draft.dart';
import 'package:flutter_code_agent/pull_request/widgets/pull_request_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_pull_request_repository.dart';
import '../support/test_app.dart';

void main() {
  late MemoryPullRequestRepository repository;
  late List<Uri> pages;
  Exception? noBrowser;

  setUp(() {
    repository = MemoryPullRequestRepository();
    pages = <Uri>[];
    noBrowser = null;
  });

  Future<void> open(
    WidgetTester tester, {
    String? branch = 'feature',
    String? main = 'main',
  }) async {
    useDesktopView(tester);
    final origin = GitRemote.parse('origin', 'https://github.com/a/b.git');
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => PullRequestDialog.show(
              context,
              GitChanges(
                root: '/p',
                files: const <GitFile>[],
                head: 'a1b2c3d',
                branch: branch,
                mainBranch: main,
                remote: origin,
                target: origin,
                proposedCount: 1,
              ),
            ),
            child: const Text('open'),
          ),
        ),
        dependencies: testDependencies(
          pullRequestRepository: repository,
          openUrl: (url) async {
            if (noBrowser case final Exception error) throw error;
            pages.add(url);
          },
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);
  Finder create() => find.byType(FilledButton);
  bool canCreate(WidgetTester tester) => tester.widget<FilledButton>(create()).onPressed != null;

  testWidgets('creates it with the edited words and opens it', (tester) async {
    await open(tester);
    expect(find.text('github.com/a/b'), findsOneWidget);
    expect(field('New branch'), findsNothing);
    await tester.enterText(field('Title'), ' feat: other ');
    await tester.enterText(field('Target branch'), 'develop');
    await tester.pump();
    await tester.tap(create());
    await tester.pumpAndSettle();
    expect(repository.opened.single, (
      base: 'develop',
      title: 'feat: other',
      body: 'Because.',
      withCli: true,
      newBranch: null,
    ));
    expect(pages.single.path, '/a/b/pull/1');
    expect(find.byType(PullRequestDialog), findsNothing);
  });

  for (final branch in const <String?>['main', null]) {
    testWidgets('on ${branch ?? 'no branch'} it asks for a new one', (tester) async {
      await open(tester, branch: branch);
      expect(tester.widget<TextField>(field('New branch')).controller!.text, 'a-thing');
      await tester.enterText(field('New branch'), ' ');
      await tester.pump();
      expect(canCreate(tester), isFalse);
      await tester.enterText(field('New branch'), 'mine');
      await tester.pump();
      await tester.tap(create());
      await tester.pumpAndSettle();
      expect(repository.opened.single.newBranch, 'mine');
    });
  }

  testWidgets('the main branch is not a new one', (tester) async {
    await open(tester, branch: 'main');
    await tester.enterText(field('New branch'), 'main');
    await tester.pump();
    expect(find.text('This is the main branch'), findsOneWidget);
    expect(canCreate(tester), isFalse);
  });

  testWidgets('without gh the page opens, and nothing is asked twice', (tester) async {
    repository.draft = const PullRequestDraft(
      title: '',
      body: '',
      subjects: <String>[],
      hasCli: false,
    );
    await open(tester);
    expect(field('Title'), findsNothing);
    expect(find.textContaining('install gh'), findsOneWidget);
    await tester.tap(find.text('Push and open the page'));
    await tester.pumpAndSettle();
    expect(repository.opened.single.withCli, isFalse);
    expect(pages.single.path, '/a/b/compare');
  });

  testWidgets('an unknown main branch has to be named', (tester) async {
    await open(tester, main: null);
    expect(canCreate(tester), isFalse);
    await tester.enterText(field('Target branch'), 'trunk');
    await tester.pump();
    expect(canCreate(tester), isTrue);
  });

  testWidgets('after a failure of gh the page is a way out', (tester) async {
    repository.error = const GitFailedException('HTTP 403');
    await open(tester);
    expect(find.text('Open the page'), findsNothing);
    await tester.tap(create());
    await tester.pumpAndSettle();
    expect(find.text('HTTP 403'), findsOneWidget);
    await tester.tap(find.text('Open the page'));
    await tester.pumpAndSettle();
    expect(repository.opened.last.withCli, isFalse);
    expect(pages, hasLength(1));
  });

  testWidgets('without a browser the address stays', (tester) async {
    noBrowser = Exception('no browser');
    await open(tester);
    await tester.tap(create());
    await tester.pumpAndSettle();
    expect(find.text('https://github.com/a/b/pull/1'), findsOneWidget);
    expect(canCreate(tester), isFalse);
  });

  testWidgets('Cancel stops it and keeps the words', (tester) async {
    repository.gate = Completer<void>().future;
    await open(tester);
    await tester.enterText(field('Title'), 'mine');
    await tester.pump();
    await tester.tap(create());
    await tester.pump();
    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.opened, isEmpty);
    expect(tester.widget<TextField>(field('Title')).controller!.text, 'mine');
    expect(canCreate(tester), isTrue);
  });

  testWidgets('commits that cannot be read are told about', (tester) async {
    repository.prepareError = const GitFailedException('fatal: bad revision');
    await open(tester);
    expect(find.text('fatal: bad revision'), findsOneWidget);
    expect(canCreate(tester), isFalse);
  });
}
