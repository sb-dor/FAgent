import 'dart:async';

import 'package:flutter_code_agent/_core/acp/agent_hub_types.dart';
import 'package:flutter_code_agent/_core/acp/session_status.dart';

/// Picks what the user wants to hear of out of the status changes of the chats: an agent finished,
/// waits, or stopped with a problem. Not what the user did (Stop), and not a turn that a queued
/// message follows at once.
final class ChatNews {
  /// Creates it; [onNews] is called with a chat and the status it came to.
  ChatNews({required this._onNews, this._finishDelay = const Duration(milliseconds: 500)});

  final void Function(int sessionId, SessionStatus status) _onNews;

  /// How long a chat must stay idle to count as finished: a queued message starts the next turn
  /// right after the last one.
  final Duration _finishDelay;

  /// Chats that just became idle.
  final Map<int, Timer> _finishing = <int, Timer>{};

  /// Takes the next status change.
  void add(SessionStatusChange change) {
    final (:sessionId, :from, :to) = change;
    // The agent is restarted (its settings changed); the turn is finished all the same.
    if (to == SessionStatus.cold && _finishing.containsKey(sessionId)) return;
    _finishing.remove(sessionId)?.cancel();
    if (from == SessionStatus.cancelling) return;
    switch (to) {
      case SessionStatus.idle
          when from == SessionStatus.running || from == SessionStatus.awaitingPermission:
        _finishing[sessionId] = Timer(_finishDelay, () {
          _finishing.remove(sessionId);
          _onNews(sessionId, to);
        });
      case SessionStatus.awaitingPermission:
        _onNews(sessionId, to);
      case SessionStatus.error || SessionStatus.setupFailed || SessionStatus.needsAuth
          when from.isBusy && from != SessionStatus.forking:
        _onNews(sessionId, to);
      case _:
        break;
    }
  }

  /// Forgets the chats that were about to count as finished.
  void dispose() {
    for (final timer in _finishing.values) {
      timer.cancel();
    }
    _finishing.clear();
  }
}
