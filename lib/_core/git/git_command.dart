import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';

/// `git status` of a working tree: path → two-letter status (`??`, ` M`,
/// `R `, …). Renames are keyed by their new path.
typedef GitStatus = Map<String, String>;

/// {@template git_command}
/// Runs `git` with the user's shell environment.
/// {@endtemplate}
final class GitCommand {
  /// {@macro git_command}
  const GitCommand({required this._environment});

  final ShellEnvironment _environment;

  /// Runs git in [folder] and returns the result whatever the exit code is.
  ///
  /// [variables] are added to the environment and [input] is its standard input. After [timeout]
  /// git is killed and a [TimeoutException] is thrown.
  Future<io.ProcessResult> run(
    String folder,
    List<String> arguments, {
    Map<String, String> variables = const <String, String>{},
    String? input,
    Duration? timeout,
  }) async {
    final process = await io.Process.start(
      _environment.which('git') ?? 'git',
      <String>['-C', folder, ...arguments],
      environment: <String, String>{..._environment.variables, ...variables},
      includeParentEnvironment: false,
    );
    // A git that ends early closes its input: the exit code says why.
    process.stdin.done.ignore();
    if (input != null) process.stdin.add(utf8.encode(input));
    process.stdin.close().ignore();
    final result = (
      process.stdout.transform(const Utf8Decoder(allowMalformed: true)).join(),
      process.stderr.transform(const Utf8Decoder(allowMalformed: true)).join(),
      process.exitCode,
    ).wait;
    // Not only a kill: a filter git started may keep the output open.
    final (stdout, stderr, exitCode) = timeout == null
        ? await result
        : await result.timeout(
            timeout.isNegative ? Duration.zero : timeout,
            onTimeout: () {
              process.kill(io.ProcessSignal.sigkill);
              throw TimeoutException('git ${arguments.join(' ')}', timeout);
            },
          );
    return io.ProcessResult(process.pid, exitCode, stdout, stderr);
  }

  /// Like [run], but returns the output and throws a [io.ProcessException] when git fails.
  Future<String> output(
    String folder,
    List<String> arguments, {
    Map<String, String> variables = const <String, String>{},
    String? input,
    Duration? timeout,
  }) async {
    final result = await run(
      folder,
      arguments,
      variables: variables,
      input: input,
      timeout: timeout,
    );
    if (result.exitCode != 0) {
      throw io.ProcessException('git', arguments, '${result.stderr}'.trim(), result.exitCode);
    }
    return '${result.stdout}';
  }

  /// The work tree [folder] is in, or `null` outside git.
  Future<String?> root(String folder) async {
    final result = await run(folder, const <String>['rev-parse', '--show-toplevel']);
    return result.exitCode == 0 ? '${result.stdout}'.trimRight() : null;
  }

  /// The status of the work tree [root], with every untracked file.
  ///
  /// With [submodules] also those the repository is set up to say nothing about.
  ///
  /// With [ignored] also the ignored files (`!!`), a folder that is ignored itself as `folder/`.
  Future<GitStatus> status(
    String root, {
    bool ignored = false,
    bool submodules = false,
    Duration? timeout,
  }) async => parseStatus(
    await output(
      root,
      <String>[
        'status',
        '--porcelain=v1',
        '-z',
        '--untracked-files=all',
        if (ignored) '--ignored=matching',
        if (submodules) '--ignore-submodules=none',
      ],
      // Git would write the dates it found into the index of the user.
      variables: const <String, String>{'GIT_OPTIONAL_LOCKS': '0'},
      timeout: timeout,
    ),
  );

  /// Parses `git status --porcelain=v1 -z` (NUL-separated; a rename is
  /// `XY new\0old\0`). Paths are never split on newlines.
  static GitStatus parseStatus(String output) {
    final status = <String, String>{};
    final fields = output.split('\u0000');
    for (var i = 0; i < fields.length; i++) {
      final field = fields[i];
      if (field.length < 4) continue;
      final code = field.substring(0, 2);
      status[field.substring(3)] = code;
      // The original path of a rename or copy follows as its own field.
      if (code.contains('R') || code.contains('C')) i++;
    }
    return status;
  }
}
