import 'dart:convert';

import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';

/// Reads what `gh pr view --json` prints.
final class PullRequestStatusConverter extends Converter<Map<String, Object?>, PullRequestStatus> {
  /// Creates the converter.
  const PullRequestStatusConverter();

  /// The fields it needs.
  static const List<String> fields = <String>[
    'number',
    'title',
    'url',
    'state',
    'isDraft',
    'headRefName',
    'baseRefName',
    'mergeable',
    'statusCheckRollup',
  ];

  static final RegExp _job = RegExp(r'/actions/runs/\d+/job/(\d+)');

  @override
  PullRequestStatus convert(Map<String, Object?> input) => PullRequestStatus(
    number: int.parse('${input['number']}'),
    title: '${input['title'] ?? ''}',
    url: Uri.parse('${input['url']}'),
    state: switch (input['state']) {
      'MERGED' => PullRequestState.merged,
      'CLOSED' => PullRequestState.closed,
      _ => PullRequestState.open,
    },
    isDraft: input['isDraft'] == true,
    base: '${input['baseRefName'] ?? ''}',
    hasConflicts: input['mergeable'] == 'CONFLICTING',
    checks: _checks(input['statusCheckRollup']),
  );

  static List<PullRequestCheck> _checks(Object? rollup) {
    if (rollup is! List) return const <PullRequestCheck>[];
    // A check that is run again is listed again.
    final latest = <(String, Object?), ({String started, PullRequestCheck check})>{};
    for (final json in rollup.whereType<Map<String, Object?>>()) {
      final check = json['context'] == null ? _run(json) : _status(json);
      if (check == null) continue;
      final key = (check.name, json['workflowName']);
      final started = '${json['startedAt'] ?? ''}';
      final known = latest[key];
      if (known == null || started.compareTo(known.started) >= 0) {
        latest[key] = (started: started, check: check);
      }
    }
    return <PullRequestCheck>[
      for (final state in CheckState.values)
        for (final (started: _, :check) in latest.values)
          if (check.state == state) check,
    ];
  }

  /// A check of GitHub Actions or of an app.
  static PullRequestCheck? _run(Map<String, Object?> json) {
    final name = json['name'];
    if (name is! String) return null;
    final url = '${json['detailsUrl'] ?? ''}';
    return PullRequestCheck(
      name: name,
      state: switch ((json['status'], json['conclusion'])) {
        ('COMPLETED', 'SUCCESS') => CheckState.passed,
        ('COMPLETED', 'FAILURE' || 'TIMED_OUT' || 'ACTION_REQUIRED' || 'STARTUP_FAILURE') =>
          CheckState.failed,
        ('COMPLETED', _) => CheckState.skipped,
        _ => CheckState.running,
      },
      url: _page(url),
      jobId: _job.firstMatch(url)?[1],
    );
  }

  /// A status another service sets.
  static PullRequestCheck _status(Map<String, Object?> json) => PullRequestCheck(
    name: '${json['context']}',
    state: switch (json['state']) {
      'SUCCESS' => CheckState.passed,
      'FAILURE' || 'ERROR' => CheckState.failed,
      _ => CheckState.running,
    },
    url: _page('${json['targetUrl'] ?? ''}'),
  );

  /// Services set the address themselves: only a web page is opened.
  static Uri? _page(String url) => switch (Uri.tryParse(url)) {
    final uri? when uri.isScheme('https') || uri.isScheme('http') => uri,
    _ => null,
  };
}
