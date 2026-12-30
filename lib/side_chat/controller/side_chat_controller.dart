import 'package:control/control.dart';
import 'package:flutter_code_agent/side_chat/data/side_chat_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:l/l.dart';

part 'side_chat_controller.freezed.dart';

/// The side chats that are open: `chats` holds the id of each under the id of the chat it is beside.
@freezed
sealed class SideChatState with _$SideChatState {
  /// Nothing is under way.
  const factory SideChatState.idle({@Default(<int, int>{}) Map<int, int> chats}) =
      SideChat$IdleState;

  /// The agent copies chat [of].
  const factory SideChatState.opening({required Map<int, int> chats, required int of}) =
      SideChat$OpeningState;

  /// [sessionId], which was beside chat [of], is a chat like any other now.
  const factory SideChatState.kept({
    required Map<int, int> chats,
    required int of,
    required int sessionId,
  }) = SideChat$KeptState;

  /// The last action failed; the side chats are what they were.
  const factory SideChatState.error({required Map<int, int> chats, Object? error}) =
      SideChat$ErrorState;
}

/// Opens, closes and keeps side chats; a chat has one at a time.
final class SideChatController extends StateController<SideChatState>
    with SequentialControllerHandler {
  /// Creates the controller.
  SideChatController({required this._repository, super.initialState = const SideChatState.idle()});

  final ISideChatRepository _repository;

  /// Opens a side chat of chat [of], named [title]; nothing while one is being opened.
  void open(int of, {required String title}) {
    if (state is SideChat$OpeningState || state.chats.containsKey(of)) return;
    handle(() async {
      setState(SideChatState.opening(chats: state.chats, of: of));
      final id = await _repository.open(of, title: title);
      setState(SideChatState.idle(chats: <int, int>{...state.chats, of: id}));
    }, error: _fail);
  }

  /// Closes the side chat of chat [of] at once and deletes it, which can take as long as its agent
  /// needs to stop.
  void close(int of) {
    final id = state.chats[of];
    if (id == null) return;
    final chats = <int, int>{...state.chats}..remove(of);
    setState(switch (state) {
      final SideChat$OpeningState opening => opening.copyWith(chats: chats),
      _ => SideChatState.idle(chats: chats),
    });
    _repository
        .close(id)
        .then<void>(
          (_) {},
          // It is gone from the window; the next start of the app deletes the rest.
          onError: (Object error, StackTrace stackTrace) =>
              l.w('SideChat | could not delete side chat $id: $error', stackTrace),
        );
  }

  /// Makes the side chat of chat [of] a chat like any other.
  void keep(int of) => handle(() async {
    final id = state.chats[of];
    if (id == null) return;
    await _repository.keep(id);
    setState(
      SideChatState.kept(chats: <int, int>{...state.chats}..remove(of), of: of, sessionId: id),
    );
  }, error: _fail);

  Future<void> _fail(Object error, StackTrace stackTrace) async =>
      setState(SideChatState.error(chats: state.chats, error: error));
}
