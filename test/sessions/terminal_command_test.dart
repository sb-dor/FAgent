import 'dart:io';

import 'package:flutter_code_agent/sessions/models/terminal_command.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = '0193c2a4-5b1e-7c3d-9f00-1234567890ab';

  test('goes on with a chat of Claude Code or Codex in its folder', () {
    expect(
      terminalCommand(agentId: 'claude', agentSessionId: id, folder: '/work/shop'),
      'cd /work/shop && claude --resume $id',
    );
    expect(
      terminalCommand(agentId: 'codex', agentSessionId: id, folder: '/work/shop'),
      'cd /work/shop && codex resume $id',
    );
  });

  test('there is none for other agents and for a chat the agent does not have', () {
    expect(terminalCommand(agentId: 'gemini', agentSessionId: id, folder: '/w'), isNull);
    expect(terminalCommand(agentId: 'custom', agentSessionId: id, folder: '/w'), isNull);
    expect(terminalCommand(agentId: 'claude', agentSessionId: null, folder: '/w'), isNull);
  });

  test('the shell takes a folder for one word, whatever is in its name', () async {
    for (final folder in <String>[
      '/work/my shop',
      "/work/it's",
      r'/work/$(touch x)`id`"$HOME"',
      '/work/a;b&c|d*?[e]~!#',
      '/work/магазин',
    ]) {
      final command = terminalCommand(agentId: 'claude', agentSessionId: id, folder: folder)!;
      final word = command.substring(
        'cd '.length,
        command.length - ' && claude --resume $id'.length,
      );
      final result = await Process.run('/bin/sh', <String>['-c', "printf '%s' $word"]);
      expect(result.stdout, folder);
    }
  });

  test('an id that is not a plain word cannot be a command or an option', () {
    expect(
      terminalCommand(agentId: 'claude', agentSessionId: 'a; rm b', folder: '/w'),
      "cd /w && claude --resume 'a; rm b'",
    );
    expect(terminalCommand(agentId: 'codex', agentSessionId: '--last', folder: '/w'), isNull);
  });
}
