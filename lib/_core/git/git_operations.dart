import 'dart:async';
import 'dart:convert';

import 'package:flutter_code_agent/_core/git/git_exceptions.dart';
import 'package:flutter_code_agent/_core/process/bounded_line_splitter.dart';
import 'package:flutter_code_agent/_core/process/grouped_process.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';

/// {@template git_operations}
/// Runs what the user starts by hand and what may take long: a commit with its hooks, a push, a
/// pull request with `gh`. A command can be cancelled, and [dispose] ends those that still run,
/// with everything they started.
/// {@endtemplate}
final class GitOperations {
  /// {@macro git_operations}
  GitOperations({required this._environment});

  final ShellEnvironment _environment;
  final Completer<void> _disposed = Completer<void>();
  final Set<Future<void>> _running = <Future<void>>{};

  /// Nobody can answer a question here: a command that wants one fails and says so.
  static const Map<String, String> _variables = <String, String>{
    'GIT_TERMINAL_PROMPT': '0',
    'GIT_EDITOR': 'true',
    'GH_PROMPT_DISABLED': '1',
    'GH_NO_UPDATE_NOTIFIER': '1',
  };

  /// How long the output may go on after the command has ended: a program a hook left behind keeps
  /// it open.
  static const Duration _outputGrace = Duration(milliseconds: 500);

  /// A password may hold an `@`, or a `/` it should have escaped; `host:8080/` is no password.
  static final RegExp _userInUrl = RegExp(r'(?<=://)(?:[^/\s]+|[^/\s:@]+:(?!\d+(?:/|\s|$))\S+)@');

  /// [text] without the user and password of the URLs in it.
  static String withoutPasswords(String text) => text.replaceAll(_userInUrl, '');

  /// Whether [executable] is installed.
  bool has(String executable) => _environment.which(executable) != null;

  /// Runs [executable] in [folder] and returns its standard output.
  ///
  /// Throws a [GitFailedException] with all it said when it fails, and a [GitCancelledException]
  /// when [cancelled] completes before it ends. One that [isShort] runs even after [dispose]: it
  /// finishes a [job].
  Future<String> run(
    String folder,
    List<String> arguments, {
    String executable = 'git',
    Map<String, String> variables = const <String, String>{},
    String? input,
    Future<void>? cancelled,
    bool isShort = false,
  }) async {
    if (_disposed.isCompleted && !isShort) throw const GitCancelledException();
    return job(
      () => _run(folder, arguments, executable, variables, input, <Future<void>>[
        if (!isShort) _disposed.future,
        ?cancelled,
      ]),
    );
  }

  /// Runs [body], several commands that belong together: [dispose] waits for its end.
  Future<T> job<T>(Future<T> Function() body) async {
    final done = Completer<void>();
    _running.add(done.future);
    try {
      return await body();
    } finally {
      _running.remove(done.future);
      done.complete();
    }
  }

  Future<String> _run(
    String folder,
    List<String> arguments,
    String executable,
    Map<String, String> variables,
    String? input,
    List<Future<void>> cancelled,
  ) async {
    final process = await GroupedProcess.start(
      _environment.which(executable) ?? executable,
      arguments,
      environment: <String, String>{..._environment.variables, ..._variables, ...variables},
      workingDirectory: folder,
    );
    final all = StringBuffer();
    final errors = process.stderrLines.listen(all.writeln).asFuture<void>();
    final output = StringBuffer();
    final reading = process.stdout.transform(const Utf8Decoder(allowMalformed: true)).listen((
      text,
    ) {
      output.write(text);
      all.write(text);
    }).asFuture<void>();
    // A command that ends early closes its input: the exit code says why.
    process.stdin.done.ignore();
    if (input != null) process.stdin.add(utf8.encode(input));
    process.stdin.close().ignore();

    final exitCode = await Future.any(<Future<int?>>[
      process.exitCode,
      for (final cancelled in cancelled) cancelled.then((_) => null),
    ]);
    if (exitCode == null) {
      await process.stop(exitAfterEof: Duration.zero, gracePeriod: const Duration(seconds: 2));
      throw const GitCancelledException();
    }
    await <Future<void>>[reading, errors].wait.timeout(_outputGrace, onTimeout: () => <void>[]);
    if (exitCode != 0) {
      throw GitFailedException(withoutPasswords(BoundedLineSplitter.stripAnsi('$all')).trim());
    }
    return '$output';
  }

  /// Ends the commands that run, and refuses new ones.
  Future<void> dispose() async {
    if (!_disposed.isCompleted) _disposed.complete();
    await List<Future<void>>.of(_running).wait;
  }
}
