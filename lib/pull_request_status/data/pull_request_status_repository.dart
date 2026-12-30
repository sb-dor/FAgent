import 'dart:convert';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:flutter_code_agent/pull_request/models/pull_request_draft.dart';
import 'package:flutter_code_agent/pull_request_status/models/check_fix_request.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status_converter.dart';
import 'package:l/l.dart';

/// Reads the pull request of a branch.
abstract interface class IPullRequestStatusRepository {
  /// The pull request of the branch of [changes]; `null` when there is none, or nobody to ask: only
  /// GitHub is asked, with a `gh` that is signed in.
  ///
  /// Throws when the answer does not come or makes no sense.
  Future<PullRequestStatus?> find(GitChanges changes);

  /// The end of the log of the failed [check], or `null` when it cannot be read.
  Future<String?> failedLog(GitChanges changes, PullRequestCheck check);
}

/// [IPullRequestStatusRepository] with `gh`.
final class PullRequestStatusRepositoryImpl implements IPullRequestStatusRepository {
  /// Creates the repository.
  const PullRequestStatusRepositoryImpl({required this._operations});

  final GitOperations _operations;

  static const PullRequestStatusConverter _converter = PullRequestStatusConverter();
  static const Duration _timeout = Duration(seconds: 20);
  static const Duration _logTimeout = Duration(seconds: 60);

  @override
  Future<PullRequestStatus?> find(GitChanges changes) async {
    final GitChanges(:branch, :remote, :target) = changes;
    if (branch == null || remote == null || target == null) return null;
    if (!changes.isPublished || target.forge != GitForge.gitHub || !_operations.has('gh')) {
      return null;
    }
    // Work on the main branch of a fork may be proposed, on that of the project itself not.
    if (changes.isOnMain && remote.path == target.path) return null;
    final String output;
    try {
      output = await _operations.run(
        changes.root,
        <String>[
          'pr',
          'view',
          headOf(remote, target, branch),
          '--repo=${target.host}/${target.path}',
          '--json=${PullRequestStatusConverter.fields.join(',')}',
        ],
        executable: 'gh',
        cancelled: Future<void>.delayed(_timeout),
      );
    } on GitFailedException catch (error) {
      if (_nobodyToAsk.hasMatch(error.output)) return null;
      rethrow;
    }
    final json = jsonDecode(output);
    if (json is! Map<String, Object?>) throw FormatException('Not a pull request', output);
    // `gh` takes a branch named 12 for the pull request 12.
    if (json['headRefName'] != branch) return null;
    return _converter.convert(json);
  }

  static final RegExp _nobodyToAsk = RegExp('no pull requests found|gh auth login');

  @override
  Future<String?> failedLog(GitChanges changes, PullRequestCheck check) async {
    final target = changes.target;
    final job = check.jobId;
    if (target == null || job == null) return null;
    try {
      final log = await _operations.run(
        changes.root,
        <String>[
          'run',
          'view',
          '--repo=${target.host}/${target.path}',
          '--job=$job',
          '--log-failed',
        ],
        executable: 'gh',
        cancelled: Future<void>.delayed(_logTimeout),
      );
      return readableLog(log);
    } on Object catch (error, stackTrace) {
      l.w('PullRequestStatus | could not read the log of ${check.name}: $error', stackTrace);
      return null;
    }
  }
}
