import 'package:control/control.dart';
import 'package:flutter_code_agent/prompt_history/data/prompt_history_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'prompt_history_controller.freezed.dart';

/// The messages the user sent before.
@freezed
sealed class PromptHistoryState with _$PromptHistoryState {
  /// Nobody asked yet.
  const factory PromptHistoryState.initial() = PromptHistory$InitialState;

  /// They are being read; [messages] is the list of the last time.
  const factory PromptHistoryState.inProgress(List<String> messages) =
      PromptHistory$InProgressState;

  /// The latest first.
  const factory PromptHistoryState.completed(List<String> messages) = PromptHistory$CompletedState;

  /// They could not be read; [messages] is the list of the last time.
  const factory PromptHistoryState.error(List<String> messages, Object error) =
      PromptHistory$ErrorState;
}

/// Reads the messages again each time the search opens; one that is already reading gives the same
/// answer.
final class PromptHistoryController extends StateController<PromptHistoryState>
    with DroppableControllerHandler {
  /// Creates the controller.
  PromptHistoryController({
    required this._repository,
    super.initialState = const PromptHistoryState.initial(),
  });

  final IPromptHistoryRepository _repository;

  /// The list there is now; `null` while the first one is being read.
  List<String>? get messages => switch (state) {
    PromptHistory$InitialState() => null,
    PromptHistory$InProgressState(:final messages) => messages.isEmpty ? null : messages,
    PromptHistory$CompletedState(:final messages) ||
    PromptHistory$ErrorState(:final messages) => messages,
  };

  /// Reads the messages of project [projectId].
  void load(int projectId) => handle(
    () async {
      setState(PromptHistoryState.inProgress(messages ?? const <String>[]));
      setState(PromptHistoryState.completed(await _repository.sent(projectId)));
    },
    error: (error, stackTrace) async =>
        setState(PromptHistoryState.error(messages ?? const <String>[], error)),
  );
}
