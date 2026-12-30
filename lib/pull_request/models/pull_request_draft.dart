import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:meta/meta.dart';

/// {@template pull_request_draft}
/// What a pull request starts with, before the user edits it.
/// {@endtemplate}
@immutable
final class PullRequestDraft {
  /// {@macro pull_request_draft}
  const PullRequestDraft({
    required this.title,
    required this.body,
    required this.subjects,
    required this.hasCli,
  });

  /// The title.
  final String title;

  /// The description.
  final String body;

  /// The first lines of its commits, the newest first; at most [GitChanges.maxSubjects].
  final List<String> subjects;

  /// `gh` is installed and signed in, so Flarness can create the pull request. Otherwise the page of
  /// the site opens.
  final bool hasCli;
}

/// A name for a new branch made of [title], or nothing when it has no Latin letters.
String branchNameFor(String title) {
  final words = title
      .replaceFirst(RegExp(r'^\w+(\([^)]*\))?!?:\s*'), '')
      .toLowerCase()
      .replaceAll(RegExp("['`’]"), '')
      .split(RegExp('[^a-z0-9]+'))
      .where((word) => word.isNotEmpty);
  final name = StringBuffer();
  for (final word in words) {
    if (name.isNotEmpty && name.length + 1 + word.length > 40) break;
    if (name.isNotEmpty) name.write('-');
    name.write(word);
  }
  return '$name';
}

/// The page where a pull request of [branch] on [remote] into [base] of [target] is made; `null`
/// when the site is not known.
Uri? comparePage({
  required GitRemote remote,
  required GitRemote target,
  required String branch,
  required String base,
}) => switch (target.forge) {
  GitForge.gitHub => Uri(
    scheme: 'https',
    host: target.host,
    port: target.port,
    path: '/${target.path}/compare/$base...${headOf(remote, target, branch)}',
    queryParameters: const <String, String>{'expand': '1'},
  ),
  // These two start from the repository with the branch and find the one it was forked from.
  GitForge.gitLab => Uri(
    scheme: 'https',
    host: remote.host,
    port: remote.port,
    path: '/${remote.path}/-/merge_requests/new',
    queryParameters: <String, String>{
      'merge_request[source_branch]': branch,
      'merge_request[target_branch]': base,
    },
  ),
  GitForge.bitbucket => Uri(
    scheme: 'https',
    host: remote.host,
    port: remote.port,
    path: '/${remote.path}/pull-requests/new',
    queryParameters: <String, String>{'source': branch, 'dest': base},
  ),
  null => null,
};

/// How GitHub names [branch] of [remote] when the pull request goes to [target].
String headOf(GitRemote remote, GitRemote target, String branch) =>
    remote.path == target.path ? branch : '${remote.owner}:$branch';
