import 'package:collection/collection.dart';
import 'package:flutter_code_agent/_core/acp/agent_definition.dart';

/// What to type in a terminal to go on there with the session [agentSessionId] of agent [agentId],
/// which works in [folder].
///
/// `null` when the agent has no session yet, or has no program that opens one by its id.
String? terminalCommand({
  required String agentId,
  required String? agentSessionId,
  required String folder,
}) {
  final resume = AgentDefinition.builtins
      .firstWhereOrNull((agent) => agent.id == agentId)
      ?.terminalResume;
  // An id that looks like an option would be read as one.
  if (resume == null || agentSessionId == null || agentSessionId.startsWith('-')) return null;
  return 'cd ${_word(folder)} && ${resume.join(' ')} ${_word(agentSessionId)}';
}

final _plain = RegExp(r'^[A-Za-z0-9_./:@%+=,-]+$');

/// [text] as one word of a shell.
String _word(String text) => _plain.hasMatch(text) ? text : "'${text.replaceAll("'", r"'\''")}'";
