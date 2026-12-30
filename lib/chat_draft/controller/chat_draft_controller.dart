import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/chat_draft/data/chat_drafts_repository.dart';
import 'package:flutter_code_agent/chat_draft/models/chat_draft.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:l/l.dart';

part 'chat_draft_controller.freezed.dart';

/// Where the draft of a chat stands.
@freezed
sealed class ChatDraftState with _$ChatDraftState {
  /// It is being read.
  const factory ChatDraftState.initial() = ChatDraft$InitialState;

  /// [draft] is what the chat had when it was opened.
  const factory ChatDraftState.loaded(ChatDraft draft) = ChatDraft$LoadedState;
}

/// Reads the draft of chat [sessionId] once and keeps what becomes of it.
final class ChatDraftController extends StateController<ChatDraftState>
    with SequentialControllerHandler {
  /// Creates the controller.
  ChatDraftController({
    required this._repository,
    required this.sessionId,
    this._delay = const Duration(milliseconds: 400),
    super.initialState = const ChatDraftState.initial(),
  });

  /// `sessions.id` of the chat.
  final int sessionId;

  final IChatDraftsRepository _repository;

  /// How long the user has to pause before the draft is written.
  final Duration _delay;

  Timer? _timer;
  ChatDraft? _unwritten;
  ChatDraft _written = ChatDraft.empty;

  /// Reads the draft.
  void load() => handle(
    () async {
      _written = await _repository.read(sessionId);
      setState(ChatDraftState.loaded(_written));
    },
    // The chat works without it.
    error: (error, stackTrace) async {
      l.w('ChatDraft | could not read the draft of chat $sessionId: $error', stackTrace);
      setState(const ChatDraftState.loaded(ChatDraft.empty));
    },
  );

  /// Keeps [draft] soon; [flush] at once.
  void save(ChatDraft draft) {
    _unwritten = draft;
    _repository.hold(sessionId, draft);
    _timer?.cancel();
    _timer = Timer(_delay, flush);
  }

  /// Writes what was not written yet.
  void flush() {
    _timer?.cancel();
    final draft = _unwritten;
    _unwritten = null;
    if (draft == null || draft == _written) return;
    _written = draft;
    // Not through `handle`: the last one is written while the chat closes.
    _repository
        .write(sessionId, draft)
        .then<void>(
          (_) {},
          onError: (Object error, StackTrace stackTrace) =>
              l.w('ChatDraft | could not keep the draft of chat $sessionId: $error', stackTrace),
        );
  }

  @override
  void dispose() {
    flush();
    super.dispose();
  }
}
