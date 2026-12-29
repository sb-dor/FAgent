import 'dart:io' as io;
import 'dart:math' as math;

import 'package:flutter_code_agent/_core/git/git_command.dart';
import 'package:path/path.dart' as p;

/// {@template copied_files}
/// Brings to a copy of a repository the files git ignores and the project does not work without.
/// {@endtemplate}
final class CopiedFiles {
  /// {@macro copied_files}
  const CopiedFiles({required this._git});

  final GitCommand _git;

  /// The name of the file that lists more of them, in the syntax of `.gitignore`.
  static const String include = '.worktreeinclude';

  static const String _claudeSettings = '.claude/settings.local.json';
  static const String _fvmSdk = '.fvm/flutter_sdk';

  /// A command line has a limit.
  static const int _filesPerCommand = 500;

  /// Copies them from [root] to [copy]. [project] is the folder of the project in the repository,
  /// `''` for all of it.
  Future<void> copy(String root, String copy, {String project = ''}) async {
    final found = <String>{
      ..._names(
        await _git.output(root, const <String>[
          'ls-files',
          '-z',
          '--others',
          '--ignored',
          '--exclude-standard',
          '--',
          '*.dart',
          ':(exclude,glob)**/build/**',
          ':(exclude,glob)**/.dart_tool/**',
        ]),
      ),
      ...await _included(root),
      for (final folder in <String>{'', project}) ...<String>[
        p.join(folder, _claudeSettings),
        p.join(folder, _fvmSdk),
      ],
    };
    final byFolder = <String, List<String>>{};
    for (final name in found) {
      final type = io.FileSystemEntity.typeSync(p.join(root, name), followLinks: false);
      final isThere =
          io.FileSystemEntity.typeSync(p.join(copy, name), followLinks: false) !=
          io.FileSystemEntityType.notFound;
      if (isThere) continue;
      if (type == io.FileSystemEntityType.link || type == io.FileSystemEntityType.file) {
        (byFolder[p.dirname(name)] ??= <String>[]).add(p.join(root, name));
      }
    }
    for (final MapEntry(key: folder, value: files) in byFolder.entries) {
      final target = io.Directory(p.join(copy, folder))..createSync(recursive: true);
      for (var i = 0; i < files.length; i += _filesPerCommand) {
        await _copy(files.sublist(i, math.min(i + _filesPerCommand, files.length)), target.path);
      }
    }
  }

  /// What the [include] files name, as far as git ignores it: a file that only is not committed
  /// yet stays behind like every other change.
  Future<List<String>> _included(String root) async {
    final listed = await _git.output(root, const <String>[
      'ls-files',
      '-z',
      '--others',
      '--ignored',
      '--exclude-per-directory=$include',
    ]);
    if (listed.isEmpty) return const <String>[];
    // Fails when none of them is ignored.
    final ignored = await _git.run(root, const <String>[
      'check-ignore',
      '-z',
      '--stdin',
    ], input: listed);
    return _names('${ignored.stdout}');
  }

  /// The files of a `-z` list. A folder in it is a repository of its own.
  static List<String> _names(String output) => <String>[
    for (final name in output.split('\u0000'))
      if (name.isNotEmpty && !name.endsWith('/')) name,
  ];

  static Future<void> _copy(List<String> files, String folder) async {
    final arguments = <String>[
      // A clone takes no room until one of the two changes.
      if (io.Platform.isMacOS) '-c',
      '-P',
      '-p',
      '--',
      ...files,
      '$folder/',
    ];
    final result = await io.Process.run('/bin/cp', arguments);
    if (result.exitCode != 0) {
      throw io.ProcessException('cp', const <String>[], '${result.stderr}'.trim(), result.exitCode);
    }
  }
}
