// Contract test: the Claude and Codex adapters report the tokens of the turn alone in the
// `usage` of the session/prompt result, which ChatUsage sums.
//
// Skipped by default (see dart_test.yaml). It spends two small turns of each agent.
//   flutter test --tags adapter --run-skipped test/contract/turn_usage_contract_test.dart
@Tags(<String>['adapter'])
library;

import 'dart:io';

import 'package:dart_acp_sdk/dart_acp_sdk.dart';
import 'package:flutter_code_agent/_core/acp/agent_connection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/chat/models/turn_usage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory project;
  late ShellEnvironment environment;

  setUpAll(() async {
    project = Directory.systemTemp.createTempSync('turn_usage_contract');
    environment = await ShellEnvironment.resolve();
  });

  tearDownAll(() => project.deleteSync(recursive: true));

  for (final definition in <AgentDefinition>[AgentDefinition.claude, AgentDefinition.codex]) {
    test('${definition.displayName} reports the usage of each turn, not a running total', () async {
      final connection = await AgentConnection.start(
        definition: definition,
        environment: environment,
        onPermissionRequest: (_) async =>
            RequestPermissionResponse(outcome: const RequestPermissionOutcomeCancelled()),
      );
      addTearDown(connection.close);
      final session = await connection.agent.createSession(
        NewSessionRequest(cwd: project.path, mcpServers: const <McpServer>[]),
      );

      Future<TurnUsage?> turn(String text) async {
        final result = await connection.requestRaw(
          'session/prompt',
          PromptRequest(
            sessionId: session.sessionId,
            prompt: <ContentBlock>[ContentBlockText(TextContent(text: text))],
          ).toJson(),
        );
        return TurnUsage.fromJson(result['usage']);
      }

      final long = await turn(
        'Without using any tools, write the numbers from one to sixty as English words, '
        'separated by commas.',
      );
      final short = await turn('Without using any tools, reply with the single word: ok');

      expect(long, isNotNull);
      expect(short, isNotNull);
      // A running total could not shrink.
      expect(short!.output, lessThan(long!.output));
    });
  }
}
