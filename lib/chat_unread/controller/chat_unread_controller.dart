import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/acp/chat_news.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';
import 'package:flutter_code_agent/chat_unread/data/chat_unread_repository.dart';
import 'package:l/l.dart';

/// The chat that is open, `null` for none, and whether the user sees it: Flarness is in front.
typedef ChatUnreadState = ({int? openChat, bool isInFront});

/// Marks the chats that have news while the user looks at something else, and shows their number in
/// the Dock while another app is in front.
final class ChatUnreadController extends StateController<ChatUnreadState>
    with SequentialControllerHandler {
  /// Creates the controller; a chat counts as finished after [finishDelay].
  ChatUnreadController({
    required this._repository,
    Duration finishDelay = const Duration(milliseconds: 500),
    super.initialState = (openChat: null, isInFront: true),
  }) {
    _news = ChatNews(onNews: _onNews, finishDelay: finishDelay);
  }

  final IChatUnreadRepository _repository;
  late final ChatNews _news;
  StreamSubscription<SessionStatusChange>? _changes;
  StreamSubscription<int>? _counts;

  int _count = 0;
  int _badge = 0;
  bool _showBadge = false;

  /// The open chat has its mark only because the user was in another app.
  bool _openHasNews = false;

  /// Starts listening to the chats.
  void watch() => handle(() async {
    await _changes?.cancel();
    _changes = _repository.statusChanges().listen(_news.add);
    await _counts?.cancel();
    _counts = _repository.unreadCount().listen((count) {
      _count = count;
      _updateBadge();
    });
  });

  /// Chat [sessionId] is open now, `null` for no chat: its news are seen.
  void look(int? sessionId) {
    if (sessionId == state.openChat) return;
    setState((openChat: sessionId, isInFront: state.isInFront));
    _openHasNews = false;
    if (sessionId != null) mark(sessionId, isUnread: false);
  }

  /// Flarness came to the front, or another app did; then the Dock shows the number of chats with
  /// news, unless [showBadge] says no.
  void setInFront({required bool isInFront, bool showBadge = true}) {
    final openChat = state.openChat;
    setState((openChat: openChat, isInFront: isInFront));
    _showBadge = !isInFront && showBadge;
    if (isInFront && _openHasNews) {
      _openHasNews = false;
      if (openChat != null) mark(openChat, isUnread: false);
    }
    _updateBadge();
  }

  void _updateBadge() {
    final badge = _showBadge ? _count : 0;
    if (badge == _badge) return;
    _badge = badge;
    _repository.setBadge(badge).onError(_log).ignore();
  }

  /// Marks chat [sessionId], or takes the mark away.
  void mark(int sessionId, {required bool isUnread}) =>
      handle(() => _repository.setUnread(sessionId, isUnread: isUnread), error: _log);

  void _onNews(int sessionId, SessionStatus status) => handle(() async {
    final chat = await _repository.chatOf(sessionId);
    if (chat == null) return;
    if (chat == state.openChat) {
      if (state.isInFront) return;
      _openHasNews = true;
    }
    await _repository.setUnread(chat, isUnread: true);
  }, error: _log);

  /// A mark that failed is not worth a message in the app.
  Future<void> _log(Object error, StackTrace stackTrace) async =>
      l.w('Unread chats: $error', stackTrace);

  @override
  void dispose() {
    _changes?.cancel().ignore();
    _counts?.cancel().ignore();
    _news.dispose();
    super.dispose();
  }
}
