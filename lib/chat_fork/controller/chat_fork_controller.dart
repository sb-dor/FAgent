import 'package:control/control.dart';
import 'package:flutter_code_agent/chat_fork/data/chat_fork_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_fork_controller.freezed.dart';

/// Where the fork of a chat stands.
@freezed
sealed class ChatForkState with _$ChatForkState {
  /// Nothing was forked yet.
  const factory ChatForkState.initial() = ChatFork$InitialState;

  /// The agent copies the chat.
  const factory ChatForkState.inProgress() = ChatFork$InProgressState;

  /// The fork failed and left no chat behind.
  const factory ChatForkState.error({Object? error}) = ChatFork$ErrorState;

  /// Chat [sessionId] of project [projectId] is the copy.
  const factory ChatForkState.completed({required int projectId, required int sessionId}) =
      ChatFork$CompletedState;
}

/// Copies one chat at a time; a second request while one runs is dropped.
final class ChatForkController extends StateController<ChatForkState>
    with DroppableControllerHandler {
  /// Creates the controller.
  ChatForkController({
    required this._repository,
    super.initialState = const ChatForkState.initial(),
  });

  final IChatForkRepository _repository;

  /// Copies chat [sessionId] of project [projectId] into a new chat named [title].
  void fork({required int projectId, required int sessionId, required String title}) =>
      handle(() async {
        setState(const ChatForkState.inProgress());
        final id = await _repository.fork(sessionId, title: title);
        setState(ChatForkState.completed(projectId: projectId, sessionId: id));
      }, error: (error, _) async => setState(ChatForkState.error(error: error)));
}
