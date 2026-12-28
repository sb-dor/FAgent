import 'dart:async';
import 'dart:io' as io;

import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/git/git_operations.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_code_agent/git_changes/models/git_remote.dart';

/// Reads the state of the repository a project is in. Never changes it and never uses the network.
abstract interface class IGitChangesRepository {
  /// The state of the repository around [folder]; `null` outside git.
  Future<GitChanges?> changes(String folder);
}

/// [IGitChangesRepository] with `git`.
final class GitChangesRepositoryImpl implements IGitChangesRepository {
  /// Creates the repository.
  const GitChangesRepositoryImpl({required this._git});

  final GitCommand _git;

  static const Duration _timeout = Duration(seconds: 20);

  @override
  Future<GitChanges?> changes(String folder) async {
    // A folder that is gone fails like one outside git.
    final root = await _git.root(folder);
    if (root == null || root.isEmpty) return null;
    final status = _status(root)..ignore();
    final (branch, head, config, remotes) = await (
      _line(root, const <String>['symbolic-ref', '-q', '--short', 'HEAD']),
      _line(root, const <String>['rev-parse', '-q', '--verify', 'HEAD^{commit}']),
      _config(root),
      _line(root, const <String>['remote']),
    ).wait;
    final files = GitFile.parse(await status);
    final names = <String>[
      for (final name in (remotes ?? '').split('\n'))
        if (name.isNotEmpty) name,
    ];
    final name = _remoteOf(branch, config, names);
    if (name == null) {
      return GitChanges(root: root, files: files, head: head, branch: branch);
    }

    final targetName = names.contains('upstream') ? 'upstream' : name;
    final (remote, target, mainBranch, published) = await (
      _remote(root, name),
      _remote(root, targetName),
      _mainBranch(root, targetName),
      branch == null
          ? Future<String?>.value()
          : _line(root, <String>['rev-parse', '-q', '--verify', 'refs/remotes/$name/$branch']),
    ).wait;
    final unpushed = <String>[
      'HEAD',
      ...published == null
          ? <String>['--not', '--remotes=$name']
          : <String>['--not', 'refs/remotes/$name/$branch'],
    ];
    final proposed = <String>[
      'HEAD',
      '--not',
      if (mainBranch == null) '--remotes=$targetName' else 'refs/remotes/$targetName/$mainBranch',
    ];
    final (subjects, unpushedCount, proposedCount) = head == null
        ? (null, 0, 0)
        : await (
            _line(root, <String>[
              'log',
              '--no-show-signature',
              '--format=%s',
              '--max-count=${GitChanges.maxSubjects}',
              ...unpushed,
            ]),
            _count(root, unpushed),
            _count(root, proposed),
          ).wait;
    return GitChanges(
      root: root,
      files: files,
      head: head,
      branch: branch,
      mainBranch: mainBranch,
      remote: remote,
      isPublished: published != null,
      unpushed: subjects == null || subjects.isEmpty ? const <String>[] : subjects.split('\n'),
      unpushedCount: unpushedCount,
      target: target,
      proposedCount: proposedCount,
    );
  }

  /// Throws a [GitFailedException] with what git said.
  Future<String> _status(String root) async {
    try {
      return await _git.output(
        root,
        const <String>['status', '--porcelain=v1', '-z', '--untracked-files=all'],
        // Git would write the dates it found into the index of the user.
        variables: const <String, String>{'GIT_OPTIONAL_LOCKS': '0'},
        timeout: _timeout,
      );
    } on io.ProcessException catch (error) {
      throw GitFailedException(GitOperations.withoutPasswords(error.message));
    } on TimeoutException {
      throw const GitFailedException('');
    }
  }

  /// The remote git would push [branch] to. One that is configured but has no name, like the URL
  /// of a fork, is none: the commits must not go to another place instead.
  static String? _remoteOf(String? branch, Map<String, String> config, List<String> names) {
    final configured = <String?>[
      if (branch != null) config['branch.$branch.pushremote'],
      config['remote.pushdefault'],
      if (branch != null) config['branch.$branch.remote'],
      // `.` is this repository: the branch follows another local one.
    ].nonNulls.where((name) => name != '.').firstOrNull;
    if (configured != null) return names.contains(configured) ? configured : null;
    return names.contains('origin') ? 'origin' : (names.length == 1 ? names.single : null);
  }

  Future<GitRemote?> _remote(String root, String name) async {
    final url = await _line(root, <String>['remote', 'get-url', '--push', name]);
    return url == null ? null : GitRemote.parse(name, url);
  }

  /// The main branch of [remote], as of the last clone or fetch.
  Future<String?> _mainBranch(String root, String remote) async {
    final prefix = 'refs/remotes/$remote/';
    final head = await _line(root, <String>['symbolic-ref', '-q', '${prefix}HEAD']);
    if (head != null && head.startsWith(prefix)) return head.substring(prefix.length);
    for (final name in const <String>['main', 'master']) {
      if (await _line(root, <String>['rev-parse', '-q', '--verify', '$prefix$name']) != null) {
        return name;
      }
    }
    return null;
  }

  Future<Map<String, String>> _config(String root) async {
    final result = await _run(root, const <String>[
      'config',
      '-z',
      '--get-regexp',
      r'^(branch\..*\.(remote|pushremote)|remote\.pushdefault)$',
    ]);
    // `<key>\n<value>\0`; sections and names come in small letters, branches as they are.
    return <String, String>{
      for (final entry in '${result?.stdout ?? ''}'.split('\u0000'))
        if (entry.indexOf('\n') case final end when end > 0)
          entry.substring(0, end): entry.substring(end + 1),
    };
  }

  Future<int> _count(String root, List<String> range) async =>
      int.tryParse(await _line(root, <String>['rev-list', '--count', ...range]) ?? '') ?? 0;

  /// What git says, without the last line end; `null` when it fails.
  Future<String?> _line(String root, List<String> arguments) async {
    final result = await _run(root, arguments);
    return result == null || result.exitCode != 0 ? null : '${result.stdout}'.trimRight();
  }

  /// `null` when git takes too long; the status does too then, and tells it.
  Future<io.ProcessResult?> _run(String root, List<String> arguments) async {
    try {
      return await _git.run(root, arguments, timeout: _timeout);
    } on TimeoutException {
      return null;
    }
  }
}
