import 'package:flutter_code_agent/_core/acp/app_tool_permission.dart';
import 'package:flutter_code_agent/app_hands/data/app_hands_repository.dart';

/// Says for a permission card what a call of `tap`, `enter_text` or `scroll` is about: the agent
/// sends only a name like `e17`, and the words come from the list the app itself made, so the agent
/// cannot call a button something else. For a point it is what that list had there. [projectOf] gives the project of a chat.
AppCallDescriber appCallDescriber({
  required IAppHandsRepository hands,
  required Future<int?> Function(int sessionId) projectOf,
}) => (sessionId, tool, arguments) async {
  final projectId = await projectOf(sessionId);
  if (projectId == null) return null;
  return switch (arguments) {
    {'element': final String element} => hands.known(projectId, element)?.label,
    {'x': final num x, 'y': final num y} =>
      hands.knownAt(projectId, x.toDouble(), y.toDouble())?.label,
    _ => null,
  };
};
