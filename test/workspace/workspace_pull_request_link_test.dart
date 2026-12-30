import 'package:flutter_code_agent/git_changes/controller/git_changes_controller.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/pull_request_status/controller/pull_request_status_controller.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';
import 'package:flutter_code_agent/workspace/widgets/controllers/workspace_pull_request_link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_git_changes_repository.dart';
import '../support/memory_pull_request_status_repository.dart';

void main() {
  late MemoryGitChangesRepository git;
  late MemoryPullRequestStatusRepository requests;
  late GitChangesController changes;
  late PullRequestStatusController status;
  late WorkspacePullRequestLink link;

  GitChanges on(
    String branch, {
    String head = 'a',
    List<GitFile> files = const <GitFile>[],
    int unpushed = 0,
  }) => GitChanges(
    root: '/p',
    branch: branch,
    head: head,
    files: files,
    isPublished: true,
    unpushedCount: unpushed,
  );

  PullRequestStatus request({CheckState? check, PullRequestState state = PullRequestState.open}) =>
      PullRequestStatus(
        number: 1,
        title: 'One',
        url: Uri.parse('https://github.com/a/b/pull/1'),
        state: state,
        checks: <PullRequestCheck>[if (check != null) PullRequestCheck(name: 'test', state: check)],
      );

  setUp(() {
    git = MemoryGitChangesRepository(next: on('feature'));
    requests = MemoryPullRequestStatusRepository(next: request());
    changes = GitChangesController(repository: git);
    status = PullRequestStatusController(repository: requests);
  });

  /// The link needs a binding, and its timer the clock of a widget test.
  void linkTest(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, (tester) async {
        link = WorkspacePullRequestLink(changes: changes, status: status);
        await body(tester);
        link.dispose();
        changes.dispose();
        status.dispose();
      });

  Future<void> read(WidgetTester tester, [GitChanges? next]) async {
    if (next != null) git.next = next;
    changes.load('/p');
    await tester.pump();
    await tester.pump();
  }

  linkTest('asks when the branch or its commits are others, not for every file', (tester) async {
    await read(tester);
    expect(requests.asked, <String>['feature']);
    await read(
      tester,
      on(
        'feature',
        files: const <GitFile>[GitFile(path: 'a', status: ' M')],
      ),
    );
    expect(requests.asked, hasLength(1));
    await read(tester, on('feature', head: 'b'));
    expect(requests.asked, hasLength(2));
    await read(tester, on('other', head: 'b'));
    expect(requests.asked.last, 'other');
    changes.clear();
    await tester.pump();
    expect(status.status, isNull);
  });

  linkTest('asks when the commits are pushed, and looks for their checks', (tester) async {
    await read(tester, on('feature', head: 'b', unpushed: 1));
    await tester.pump(const Duration(minutes: 5));
    final before = requests.asked.length;
    await read(tester, on('feature', head: 'b'));
    expect(requests.asked, hasLength(before + 1));
    await tester.pump(const Duration(seconds: 30));
    expect(requests.asked, hasLength(before + 2));
  });

  linkTest('asks every half minute while checks run', (tester) async {
    requests.next = request(check: CheckState.running);
    await read(tester);
    await tester.pump(const Duration(seconds: 29));
    expect(requests.asked, hasLength(1));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 30));
    }
    expect(requests.asked, hasLength(11));

    requests.next = request(check: CheckState.passed);
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(minutes: 5));
    expect(requests.asked, hasLength(12));
  });

  linkTest('looks a few times whether the checks of new commits have begun', (tester) async {
    await read(tester);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 30));
    }
    expect(requests.asked, hasLength(1 + WorkspacePullRequestLink.firstLooks));
  });

  linkTest('leaves GitHub alone without an open request', (tester) async {
    requests.next = null;
    await read(tester);
    await tester.pump(const Duration(minutes: 5));
    expect(requests.asked, hasLength(1));
    requests.next = request(state: PullRequestState.merged, check: CheckState.running);
    await read(tester, on('feature', head: 'b'));
    await tester.pump(const Duration(minutes: 5));
    expect(requests.asked, hasLength(2));
  });

  linkTest('rests while the window is behind others and asks when it comes back', (tester) async {
    requests.next = request(check: CheckState.running);
    await read(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(minutes: 5));
    expect(requests.asked, hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(requests.asked, hasLength(2));
    await tester.pump(const Duration(seconds: 30));
    expect(requests.asked, hasLength(3));
  });
}
