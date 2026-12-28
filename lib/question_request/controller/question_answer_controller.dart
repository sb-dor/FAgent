import 'package:control/control.dart';
import 'package:flutter_code_agent/question_request/data/question_answer_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'question_answer_controller.freezed.dart';

@freezed
sealed class QuestionAnswerState with _$QuestionAnswerState {
  const factory QuestionAnswerState.initial() = QuestionAnswer$InitialState;

  const factory QuestionAnswerState.inProgress() = QuestionAnswer$InProgressState;

  const factory QuestionAnswerState.error({Object? error}) = QuestionAnswer$ErrorState;

  /// [accepted] is `false` when the question was already closed (a late click).
  const factory QuestionAnswerState.completed({required bool accepted}) =
      QuestionAnswer$CompletedState;
}

/// Sends the user's answer to a question card; double clicks are dropped.
final class QuestionAnswerController extends StateController<QuestionAnswerState>
    with DroppableControllerHandler {
  QuestionAnswerController({
    required this._repository,
    super.initialState = const QuestionAnswerState.initial(),
  });

  final IQuestionAnswerRepository _repository;

  /// Answers with [content], or skips the question when it is `null`.
  void answer({
    required int sessionId,
    required String requestId,
    required Map<String, Object?>? content,
  }) => handle(() async {
    setState(const QuestionAnswerState.inProgress());
    final accepted = _repository.answer(
      sessionId: sessionId,
      requestId: requestId,
      content: content,
    );
    setState(QuestionAnswerState.completed(accepted: accepted));
  }, error: (error, stackTrace) async => setState(QuestionAnswerState.error(error: error)));
}
