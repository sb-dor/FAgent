import 'package:flutter_code_agent/_core/app_mcp/app_mcp_tool.dart';
import 'package:flutter_code_agent/change_comments/data/agent_comments_repository.dart';

/// `comment_on_change`: a finding at a line of what the chat changed.
final class CommentOnChangeTool implements AppMcpTool {
  /// Creates the tool.
  const CommentOnChangeTool({required this._comments});

  final IAgentCommentsRepository _comments;

  @override
  String get name => 'comment_on_change';

  @override
  String get description =>
      'Leaves a comment at a line of a change of this chat, where the user reads it in the Changes '
      'tab. Use it for the findings when the user asks for a review of the changes. Changes no file.';

  @override
  Map<String, Object?> get inputSchema => const {
    'type': 'object',
    'additionalProperties': false,
    'required': <String>['path', 'code', 'comment'],
    'properties': <String, Object?>{
      'path': <String, Object?>{
        'type': 'string',
        'description': 'The changed file, absolute or relative to the project folder.',
      },
      'code': <String, Object?>{
        'type': 'string',
        'description':
            'The line, exactly as it is in the change and without + or -. When the change has it '
            'more than once, the lines before it too: the comment stands at the last one.',
      },
      'comment': <String, Object?>{
        'type': 'string',
        'description': 'What is wrong with it, in a sentence or two, in the language of the user.',
      },
    },
  };

  @override
  Future<AppMcpResult> call(AppMcpCaller caller, Map<String, Object?> arguments) async {
    final (path, code, comment) = (arguments['path'], arguments['code'], arguments['comment']);
    for (final (name, value) in <(String, Object?)>[
      ('path', path),
      ('code', code),
      ('comment', comment),
    ]) {
      if (value is! String || value.trim().isEmpty) {
        return AppMcpError('The $name argument is required');
      }
    }
    try {
      await _comments.add(
        caller.sessionId,
        path: (path! as String).trim(),
        code: code! as String,
        text: (comment! as String).trim(),
      );
      return const AppMcpText('The user sees the comment at the line.');
    } on NoLineException catch (exception) {
      return AppMcpError(exception.message);
    }
  }
}
