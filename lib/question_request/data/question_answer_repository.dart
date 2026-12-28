import 'package:flutter_code_agent/_core/acp/agent_hub.dart';

/// Answers the agent's questions.
abstract interface class IQuestionAnswerRepository {
  /// Answers [requestId] of chat [sessionId] with [content], or skips it when [content] is `null`.
  /// Returns `false` when the question is no longer open.
  bool answer({
    required int sessionId,
    required String requestId,
    required Map<String, Object?>? content,
  });
}

/// AgentHub-backed [IQuestionAnswerRepository].
final class QuestionAnswerRepositoryImpl implements IQuestionAnswerRepository {
  /// Creates the repository.
  QuestionAnswerRepositoryImpl({required this._hub});

  final AgentHub _hub;

  @override
  bool answer({
    required int sessionId,
    required String requestId,
    required Map<String, Object?>? content,
  }) => content == null
      ? _hub.skipQuestion(sessionId, requestId)
      : _hub.answerQuestion(sessionId, requestId, content);
}
