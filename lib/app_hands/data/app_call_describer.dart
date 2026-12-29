import 'package:flutter_code_agent/_core/acp/app_tool_permission.dart';
import 'package:flutter_code_agent/app_hands/data/app_hands_repository.dart';

/// Says for a permission card what a call of `tap`, `enter_text` or `scroll` is about: the agent
/// sends only a name like `e17`, and the words come from the list the app itself made, so the agent
/// cannot call a button something else. [projectOf] gives the project of a chat.
AppCallDescriber appCallDescriber({
  required IAppHandsRepository hands,
  required Future<int?> Function(int sessionId) projectOf,
}) => (sessionId, tool, arguments) async {
  final element = arguments['element'];
  if (element is! String) return null;
  final projectId = await projectOf(sessionId);
  return projectId == null ? null : hands.known(projectId, element)?.label;
};
