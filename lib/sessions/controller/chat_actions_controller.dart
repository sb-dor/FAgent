import 'package:control/control.dart';
import 'package:flutter_code_agent/sessions/data/sessions_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_actions_controller.freezed.dart';

/// What the last action on a chat did.
@freezed
sealed class ChatActionsState with _$ChatActionsState {
  /// Nothing was done yet.
  const factory ChatActionsState.idle() = ChatActions$IdleState;

  /// An action is running.
  const factory ChatActionsState.inProgress() = ChatActions$InProgressState;

  /// Chat [sessionId] was renamed.
  const factory ChatActionsState.renamed({required int sessionId}) = ChatActions$RenamedState;

  /// Chat [sessionId] was deleted.
  const factory ChatActionsState.deleted({required int sessionId}) = ChatActions$DeletedState;

  /// Chat [sessionId] was put away.
  const factory ChatActionsState.archived({required int sessionId}) = ChatActions$ArchivedState;

  /// Chat [sessionId] is back in the sidebar.
  const factory ChatActionsState.unarchived({required int sessionId}) = ChatActions$UnarchivedState;

  /// Chat [sessionId] was left as it is: its agent is working.
  const factory ChatActionsState.busy({required int sessionId}) = ChatActions$BusyState;

  /// The action failed.
  const factory ChatActionsState.failed({required Object error}) = ChatActions$FailedState;
}

/// Renames, pins, puts away and deletes chats, one at a time.
final class ChatActionsController extends StateController<ChatActionsState>
    with SequentialControllerHandler {
  ChatActionsController({
    required this._repository,
    super.initialState = const ChatActionsState.idle(),
  });

  final ISessionsRepository _repository;

  /// Names chat [sessionId] [title]; an empty name changes nothing.
  void rename(int sessionId, String title) => handle(() async {
    setState(const ChatActionsState.inProgress());
    await _repository.rename(sessionId, title);
    setState(ChatActionsState.renamed(sessionId: sessionId));
  }, error: (error, _) async => setState(ChatActionsState.failed(error: error)));

  /// Puts chat [sessionId] above the others of its project, or back among them.
  void pin(int sessionId, {required bool isPinned}) => handle(() async {
    setState(const ChatActionsState.inProgress());
    await _repository.pin(sessionId, isPinned: isPinned);
    setState(const ChatActionsState.idle());
  }, error: (error, _) async => setState(ChatActionsState.failed(error: error)));

  /// Puts chat [sessionId] away; one whose agent works stays.
  void archive(int sessionId) => _unlessBusy(
    sessionId,
    _repository.archive,
    then: ChatActionsState.archived(sessionId: sessionId),
  );

  /// Brings chat [sessionId] back.
  void unarchive(int sessionId) => handle(() async {
    setState(const ChatActionsState.inProgress());
    await _repository.unarchive(sessionId);
    setState(ChatActionsState.unarchived(sessionId: sessionId));
  }, error: (error, _) async => setState(ChatActionsState.failed(error: error)));

  /// Deletes chat [sessionId] with its history; one whose agent works is kept.
  void delete(int sessionId) => _unlessBusy(
    sessionId,
    _repository.delete,
    then: ChatActionsState.deleted(sessionId: sessionId),
  );

  void _unlessBusy(
    int sessionId,
    Future<void> Function(int sessionId) action, {
    required ChatActionsState then,
  }) => handle(() async {
    setState(const ChatActionsState.inProgress());
    try {
      await action(sessionId);
    } on ChatBusyException {
      setState(ChatActionsState.busy(sessionId: sessionId));
      return;
    }
    setState(then);
  }, error: (error, _) async => setState(ChatActionsState.failed(error: error)));
}
