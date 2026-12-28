import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/branch_push/data/branch_push_repository.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:flutter_code_agent/pull_request/models/pull_request_draft.dart';

/// Opens pull requests.
abstract interface class IPullRequestRepository {
  /// What a pull request with the commits of [changes], which `canPropose`, starts with.
  Future<PullRequestDraft> prepare(GitChanges changes);

  /// Pushes the branch and creates a pull request into [base], and returns its address. Without
  /// [withCli] nothing is created: it returns the page of the site where the user does that.
  ///
  /// With [newBranch] the commits get a branch of this name first. A call that failed half way can
  /// be repeated.
  ///
  /// Throws [FilesInUseException] when an agent works in the repository and a branch has to be
  /// made, [BranchMovedException] when there are other commits than those of [changes], and a
  /// `GitFailedException` with what git or `gh` said.
  Future<Uri> open(
    GitChanges changes, {
    required String base,
    required String title,
    required String body,
    required bool withCli,
    String? newBranch,
    Future<void>? cancelled,
  });
}

/// [IPullRequestRepository] with `gh`, or the pages of the site.
final class PullRequestRepositoryImpl implements IPullRequestRepository {
  /// Creates the repository.
  const PullRequestRepositoryImpl({
    required this._operations,
    required this._push,
    required this._hub,
  });

  final GitOperations _operations;
  final IBranchPushRepository _push;
  final AgentHub _hub;

  /// `gh` asks its server whether the sign-in is still good.
  static const Duration _signInTimeout = Duration(seconds: 8);

  @override
  Future<PullRequestDraft> prepare(GitChanges changes) async {
    final target = changes.target!;
    final main = changes.mainBranch;
    final hasCli = _isSignedIn(changes.root, target);
    final log = await _operations.run(changes.root, <String>[
      'log',
      '--no-show-signature',
      '-z',
      '--format=%s%n%b',
      '--max-count=${GitChanges.maxSubjects}',
      changes.head!,
      '--not',
      if (main == null) '--remotes=${target.name}' else 'refs/remotes/${target.name}/$main',
    ]);
    final commits = <String>[
      for (final commit in log.split('\u0000'))
        if (commit.trim().isNotEmpty) commit.trim(),
    ];
    final subjects = <String>[for (final commit in commits) commit.split('\n').first];
    return PullRequestDraft(
      title: subjects.lastOrNull ?? '',
      body: commits.length == 1
          ? _withoutTrailers(commits.single.split('\n').skip(1).join('\n').trim())
          : subjects.reversed.map((subject) => '- $subject').join('\n'),
      subjects: subjects,
      hasCli: await hasCli,
    );
  }

  /// The lines about who wrote a commit say nothing about the change.
  static String _withoutTrailers(String body) => body
      .replaceFirst(
        RegExp(r'(\n|^)((Co-authored-by|Signed-off-by): .*(\n|$))+$', caseSensitive: false),
        '',
      )
      .trim();

  Future<bool> _isSignedIn(String root, GitRemote target) async {
    if (target.forge != GitForge.gitHub || !_operations.has('gh')) return false;
    try {
      await _operations.run(
        root,
        <String>['auth', 'status', '--hostname', target.host],
        executable: 'gh',
        cancelled: Future<void>.delayed(_signInTimeout),
      );
      return true;
    } on GitFailedException {
      return false;
    } on GitCancelledException {
      return false;
    }
  }

  @override
  Future<Uri> open(
    GitChanges changes, {
    required String base,
    required String title,
    required String body,
    required bool withCli,
    String? newBranch,
    Future<void>? cancelled,
  }) async {
    final GitChanges(:root) = changes;
    final remote = changes.remote!;
    final target = changes.target!;
    if (newBranch != null) await _switchTo(changes, newBranch, cancelled);
    final branch = newBranch ?? changes.branch!;
    await _push.push(
      root,
      remote: remote.name,
      branch: branch,
      head: changes.head!,
      cancelled: cancelled,
    );
    if (!withCli) {
      return comparePage(remote: remote, target: target, branch: branch, base: base)!;
    }
    try {
      final output = await _operations.run(
        root,
        <String>[
          'pr',
          'create',
          '--repo=${target.host}/${target.path}',
          '--head=${headOf(remote, target, branch)}',
          '--base=$base',
          '--title=$title',
          '--body-file=-',
        ],
        executable: 'gh',
        input: body,
        cancelled: cancelled,
      );
      return _pullRequestIn(output) ??
          comparePage(remote: remote, target: target, branch: branch, base: base)!;
    } on GitFailedException catch (error) {
      // The push has updated the pull request there already is.
      if (error.output.contains('already exists')) {
        if (_pullRequestIn(error.output) case final uri?) return uri;
      }
      rethrow;
    }
  }

  static Uri? _pullRequestIn(String output) {
    final match = RegExp(r'https://\S+/pull/\d+').firstMatch(output);
    return match == null ? null : Uri.parse(match[0]!);
  }

  /// Makes the branch [name] here, unless an earlier try did. Git refuses a name that is taken,
  /// also the one of the branch the commits are on.
  Future<void> _switchTo(GitChanges changes, String name, Future<void>? cancelled) =>
      _hub.whileIdle(changes.root, () async {
        final GitChanges(:root) = changes;
        final now = await _operations.run(root, const <String>['rev-parse', 'HEAD']);
        if (now.trim() != changes.head) throw const BranchMovedException();
        try {
          final current = await _operations.run(root, const <String>[
            'symbolic-ref',
            '-q',
            '--short',
            'HEAD',
          ]);
          if (current.trim() == name && name != changes.branch) return;
        } on GitFailedException {
          // No branch is checked out.
        }
        await _operations.run(root, <String>[
          'switch',
          '--no-track',
          '--create=$name',
        ], cancelled: cancelled);
      });
}
