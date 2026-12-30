import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_code_agent/git_changes/controller/git_changes_controller.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:flutter_code_agent/pull_request_status/controller/pull_request_status_controller.dart';
import 'package:flutter_code_agent/pull_request_status/models/pull_request_status.dart';

/// What GitHub is asked about: the branch, its commits, and how many of them it does not have.
typedef _Commits = (String, String?, String?, bool, int, GitRemote?);

/// {@template workspace_pull_request_link}
/// Keeps the pull request of the selected project's branch fresh, as long as the window lives.
///
/// GitHub is asked when the branch or its commits are others or were pushed, when the window comes back to the
/// front, and every [_interval] while checks run and the window is in front.
/// {@endtemplate}
class WorkspacePullRequestLink {
  /// {@macro workspace_pull_request_link}
  WorkspacePullRequestLink({required this._changes, required this._status}) {
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) => _isInFront = state == AppLifecycleState.resumed,
      onResume: refresh,
    );
    _changes.addListener(_onChanges);
    _status.addListener(_watch);
    _onChanges();
  }

  final GitChangesController _changes;
  final PullRequestStatusController _status;
  late final AppLifecycleListener _lifecycle;

  static const Duration _interval = Duration(seconds: 30);

  /// GitHub needs a moment to begin the checks of new commits: so often it is asked again although
  /// nothing runs yet.
  @visibleForTesting
  static const int firstLooks = 3;

  _Commits? _branch;
  bool _isInFront = true;
  int _looks = 0;
  Timer? _timer;

  /// Asks again.
  void refresh() {
    if (_changes.changes case final changes?) _status.load(changes);
  }

  void _onChanges() {
    final changes = _changes.changes;
    final branch = _keyOf(changes);
    if (branch == _branch) return;
    _branch = branch;
    _looks = firstLooks;
    changes == null ? _status.clear() : _status.load(changes);
    _watch();
  }

  static _Commits? _keyOf(GitChanges? changes) => changes == null
      ? null
      : (
          changes.root,
          changes.branch,
          changes.head,
          changes.isPublished,
          changes.unpushedCount,
          changes.target,
        );

  bool get _isWorthAsking => switch (_status.status) {
    final status? => status.isRunning || (status.state == PullRequestState.open && _looks > 0),
    null => false,
  };

  void _watch() {
    if (!_isWorthAsking) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(_interval, (_) {
      if (!_isInFront) return;
      if (_looks > 0) _looks--;
      refresh();
      _watch();
    });
  }

  /// Stops asking. The controllers belong to the window.
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    _changes.removeListener(_onChanges);
    _status.removeListener(_watch);
  }
}
