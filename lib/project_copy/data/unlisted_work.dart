import 'dart:io' as io;

import 'package:collection/collection.dart';
import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:flutter_code_agent/project_copy/data/copied_files.dart';
import 'package:path/path.dart' as p;

/// {@template unlisted_work}
/// Finds the work in a copy that `git status` and `git log` of it say nothing about, and that goes
/// with its folder.
/// {@endtemplate}
final class UnlistedWork {
  /// {@macro unlisted_work}
  const UnlistedWork({required this._git});

  final GitCommand _git;

  /// Local settings, when no `.worktreeinclude` names them.
  static const List<String> _localFiles = <String>[
    '.env',
    '.env.*',
    'key.properties',
    '**/config/*.local.json',
  ];

  /// How many local files (keys, settings) of the worktree [copy] git ignores and [project], the
  /// root of the repository, has not or has with another content. A generated file is none.
  Future<int> localFiles(String copy, String? project) async {
    final listed = await _git.output(copy, <String>[
      'ls-files',
      '-z',
      '--others',
      '--ignored',
      '--exclude-per-directory=${CopiedFiles.include}',
      for (final pattern in _localFiles) '--exclude=$pattern',
      '--',
      ':(exclude,glob)**/build/**',
      ':(exclude,glob)**/.dart_tool/**',
      ':(exclude,glob)**/*.g.dart',
    ]);
    if (listed.isEmpty) return 0;
    // One that git does not ignore is in the status. It fails when none of them is ignored.
    final ignored = await _git.run(copy, const <String>[
      'check-ignore',
      '-z',
      '--stdin',
    ], input: listed);
    var count = 0;
    for (final name in _names('${ignored.stdout}')) {
      final file = io.File(p.join(copy, name));
      if (!file.existsSync()) continue;
      if (project == null || !await _isSame(file, io.File(p.join(project, name)))) count++;
    }
    return count;
  }

  static Future<bool> _isSame(io.File one, io.File other) async =>
      other.existsSync() &&
      one.lengthSync() == other.lengthSync() &&
      const ListEquality<int>().equals(await one.readAsBytes(), await other.readAsBytes());

  /// How many commits in the submodules of the worktree [copy] neither a remote has nor the
  /// submodule of [project]. The repositories of the submodules are deleted with a worktree.
  Future<int> submoduleCommits(String copy, String? project) async {
    if (!io.File(p.join(copy, '.gitmodules')).existsSync()) return 0;
    final folders = _names(
      await _git.output(copy, const <String>[
        'submodule',
        '--quiet',
        'foreach',
        '--recursive',
        r'printf "%s\0" "$displaypath"',
      ]),
    );
    var count = 0;
    for (final folder in folders) {
      final commits = await _git.output(p.join(copy, folder), const <String>[
        'rev-list',
        'HEAD',
        '--branches',
        '--not',
        '--remotes',
      ]);
      if (commits.isEmpty) continue;
      final original = project == null ? null : p.join(project, folder);
      final known = original == null || !io.Directory(original).existsSync()
          ? null
          : await _git.run(original, const <String>['cat-file', '--batch-check'], input: commits);
      count += known == null || known.exitCode != 0
          ? '\n'.allMatches(commits).length
          : ' missing\n'.allMatches('${known.stdout}').length;
    }
    return count;
  }

  static List<String> _names(String output) => <String>[
    for (final name in output.split('\u0000'))
      if (name.isNotEmpty) name,
  ];
}
