import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/acp/chat_news.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/chat_unread/data/chat_unread_repository.dart';
import 'package:l/l.dart';

/// The chat the user looks at; `null` for none.
typedef ChatUnreadState = ({int? openChat});

/// Marks the chats that have news while the user looks at something else.
final class ChatUnreadController extends StateController<ChatUnreadState>
    with SequentialControllerHandler {
  /// Creates the controller; a chat counts as finished after [finishDelay].
  ChatUnreadController({
    required this._repository,
    Duration finishDelay = const Duration(milliseconds: 500),
    super.initialState = (openChat: null),
  }) {
    _news = ChatNews(onNews: _onNews, finishDelay: finishDelay);
  }

  final IChatUnreadRepository _repository;
  late final ChatNews _news;
  StreamSubscription<SessionStatusChange>? _changes;

  /// Starts listening to the chats.
  void watch() => handle(() async {
    await _changes?.cancel();
    _changes = _repository.statusChanges().listen(_news.add);
  });

  /// The user looks at chat [sessionId] now, `null` for no chat: its news are seen.
  void look(int? sessionId) {
    if (sessionId == state.openChat) return;
    setState((openChat: sessionId));
    if (sessionId != null) mark(sessionId, isUnread: false);
  }

  /// Marks chat [sessionId], or takes the mark away.
  void mark(int sessionId, {required bool isUnread}) =>
      handle(() => _repository.setUnread(sessionId, isUnread: isUnread), error: _log);

  void _onNews(int sessionId, SessionStatus status) => handle(() async {
    final chat = await _repository.chatOf(sessionId);
    if (chat != null && chat != state.openChat) await _repository.setUnread(chat, isUnread: true);
  }, error: _log);

  /// A mark that failed is not worth a message in the app.
  Future<void> _log(Object error, StackTrace stackTrace) async =>
      l.w('Unread chats: $error', stackTrace);

  @override
  void dispose() {
    _changes?.cancel().ignore();
    _news.dispose();
    super.dispose();
  }
}
