import 'package:flutter_code_agent/shell_command/models/shell_command.dart';
import 'package:flutter_code_agent/shell_command/models/shell_command_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one line that starts with ! is a command', () {
    expect(shellCommandOf('!git status'), 'git status');
    expect(shellCommandOf('!  ls -la  '), 'ls -la');
    expect(shellCommandOf('!'), '');
    expect(shellCommandOf('git status'), isNull);
    expect(shellCommandOf(' !git status'), isNull);
    // Something may have been added below by a button of the app.
    expect(shellCommandOf('!rm\n\nA comment'), isNull);
  });

  test('a text of somebody else is never a command', () {
    expect(shellCommandOf(asPlainMessage('!rm -rf .')), isNull);
    expect(asPlainMessage('!rm -rf .').trim(), '!rm -rf .');
    expect(asPlainMessage('Fix it!'), 'Fix it!');
  });

  test('what it printed is a block with the command and how it ended', () {
    const result = ShellCommandResult(command: 'flutter test', output: 'a\nb', exitCode: 1);
    expect(result.forMessage(), '```console\n\$ flutter test\na\nb\n[exit code 1]\n```');
    expect(
      const ShellCommandResult(command: 'true', output: '', exitCode: 0).forMessage(),
      '```console\n\$ true\n[exit code 0]\n```',
    );
    expect(
      const ShellCommandResult(
        command: 'serve',
        output: 'last',
        isCut: true,
        end: ShellCommandEnd.timedOut,
      ).forMessage(),
      '```console\n\$ serve\n[only the end of the output]\nlast\n[ended by the time limit]\n```',
    );
    expect(
      const ShellCommandResult(
        command: 'cat a.md',
        output: '```dart\n```',
        exitCode: 0,
      ).forMessage(),
      startsWith('````console\n'),
    );
  });
}
