import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status_converter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const converter = PullRequestStatusConverter();

  Map<String, Object?> run(
    String name, {
    String status = 'COMPLETED',
    String conclusion = 'SUCCESS',
    String workflow = 'CI',
    String started = '2026-12-30T10:00:00Z',
    String url = '',
  }) => <String, Object?>{
    '__typename': 'CheckRun',
    'name': name,
    'status': status,
    'conclusion': conclusion,
    'workflowName': workflow,
    'startedAt': started,
    'detailsUrl': url,
  };

  Map<String, Object?> request(List<Object?> checks, {String state = 'OPEN'}) => <String, Object?>{
    'number': 12,
    'title': 'Cart',
    'url': 'https://github.com/a/b/pull/12',
    'state': state,
    'isDraft': true,
    'baseRefName': 'main',
    'mergeable': 'CONFLICTING',
    'statusCheckRollup': checks,
  };

  CheckState stateOf(Map<String, Object?> check) =>
      converter.convert(request(<Object?>[check])).checks.single.state;

  test('the request itself', () {
    final status = converter.convert(request(const <Object?>[]));
    expect(status.number, 12);
    expect(status.title, 'Cart');
    expect(status.url, Uri.parse('https://github.com/a/b/pull/12'));
    expect(status.state, PullRequestState.open);
    expect(status.isDraft, isTrue);
    expect(status.base, 'main');
    expect(status.hasConflicts, isTrue);
    expect(
      converter.convert(request(const <Object?>[], state: 'MERGED')).state,
      PullRequestState.merged,
    );
    expect(
      converter.convert(request(const <Object?>[], state: 'CLOSED')).state,
      PullRequestState.closed,
    );
  });

  test('how a check of GitHub Actions went', () {
    expect(stateOf(run('a')), CheckState.passed);
    for (final failed in <String>['FAILURE', 'TIMED_OUT', 'ACTION_REQUIRED', 'STARTUP_FAILURE']) {
      expect(stateOf(run('a', conclusion: failed)), CheckState.failed, reason: failed);
    }
    for (final skipped in <String>['SKIPPED', 'NEUTRAL', 'CANCELLED', 'STALE']) {
      expect(stateOf(run('a', conclusion: skipped)), CheckState.skipped, reason: skipped);
    }
    for (final running in <String>['QUEUED', 'IN_PROGRESS', 'WAITING', 'PENDING']) {
      expect(stateOf(run('a', status: running, conclusion: '')), CheckState.running);
    }
  });

  test('how a check of another service went', () {
    Map<String, Object?> context(String state) => <String, Object?>{
      '__typename': 'StatusContext',
      'context': 'ci/other',
      'state': state,
      'targetUrl': 'https://ci.example.com/1',
    };
    expect(stateOf(context('SUCCESS')), CheckState.passed);
    expect(stateOf(context('FAILURE')), CheckState.failed);
    expect(stateOf(context('ERROR')), CheckState.failed);
    expect(stateOf(context('PENDING')), CheckState.running);
    final check = converter.convert(request(<Object?>[context('ERROR')])).checks.single;
    expect(check.name, 'ci/other');
    expect(check.url, Uri.parse('https://ci.example.com/1'));
    expect(check.jobId, isNull);
  });

  test('only GitHub Actions have a job whose log can be read', () {
    final check = converter
        .convert(
          request(<Object?>[run('a', url: 'https://github.com/a/b/actions/runs/52/job/163')]),
        )
        .checks
        .single;
    expect(check.jobId, '163');
  });

  test('the last try of a check counts, and the failed ones come first', () {
    final status = converter.convert(
      request(<Object?>[
        run('slow', status: 'QUEUED', conclusion: ''),
        run('test', conclusion: 'FAILURE'),
        run('test', started: '2026-12-30T11:00:00Z'),
        run('test', workflow: 'Release', conclusion: 'FAILURE'),
        run('lint'),
      ]),
    );
    expect(status.checks.map((check) => (check.name, check.state)), <(String, CheckState)>[
      ('test', CheckState.failed),
      ('slow', CheckState.running),
      ('test', CheckState.passed),
      ('lint', CheckState.passed),
    ]);
    expect(status.count(CheckState.passed), 2);
  });

  test('a check that waits to run again is not the old result', () {
    final status = converter.convert(
      request(<Object?>[
        run('test', status: 'QUEUED', conclusion: '', started: '0001-01-01T00:00:00Z'),
        run('test', conclusion: 'FAILURE'),
        run('lint', conclusion: 'FAILURE'),
        run('lint', status: 'QUEUED', conclusion: '', started: ''),
      ]),
    );
    expect(status.checks.map((check) => (check.name, check.state)), <(String, CheckState)>[
      ('test', CheckState.running),
      ('lint', CheckState.running),
    ]);
  });

  test('what is missing or odd does not throw', () {
    final status = converter.convert(<String, Object?>{
      'number': 1,
      'url': 'https://github.com/a/b/pull/1',
      'statusCheckRollup': <Object?>[null, 'x', <String, Object?>{}],
    });
    expect(status.checks, isEmpty);
    expect(status.hasConflicts, isFalse);
  });
}
