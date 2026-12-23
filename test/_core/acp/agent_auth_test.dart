import 'dart:io';

import 'package:flutter_code_agent/_core/acp/agent_auth.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late AgentAuth auth;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('agent_auth_test');
    auth = AgentAuth(
      environment: const ShellEnvironment(<String, String>{'PATH': '/usr/bin:/bin'}),
    );
  });

  tearDown(() async {
    await auth.dispose();
    temp.deleteSync(recursive: true);
  });

  /// Runs a login whose command is the shell [script].
  AgentLogin login(String script) {
    final executable = File('${temp.path}/agent')..writeAsStringSync('#!/bin/sh\n$script\n');
    Process.runSync('chmod', <String>['755', executable.path]);
    return auth.login(
      AgentDefinition(
        id: 'scripted',
        displayName: 'Scripted',
        executable: executable.path,
        loginArguments: const <String, List<String>>{'login': <String>[]},
      ),
      'login',
    );
  }

  test('a login completes after its last output, not at the exit of the command', () async {
    final running = login('(sleep 0.3; echo "on stdout"; echo "on stderr" >&2) &\nexit 0');

    expect(await running.succeeded, isTrue);

    expect(running.output.value, containsAll(<String>['on stdout', 'on stderr']));
  });

  test('a failed login still has its output', () async {
    final running = login('(sleep 0.3; echo "Login expired" >&2) &\nexit 1');

    expect(await running.succeeded, isFalse);

    expect(running.output.value, contains('Login expired'));
  });

  test('a background process that keeps the output open does not hold the login', () async {
    final running = login('echo "Logged in"\nsleep 6 &\nexit 0');

    expect(await running.succeeded.timeout(const Duration(seconds: 4)), isTrue);

    expect(running.output.value, contains('Logged in'));
  });
}
