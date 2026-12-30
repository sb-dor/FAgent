import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/chat/models/chat_view.dart';

/// {@template chat_handle}
/// What the workspace may use of the open chat: its latest [view], a way to put text into its
/// composer and one to focus it. Published by the chat after every new view.
/// {@endtemplate}
@immutable
final class ChatHandle {
  /// {@macro chat_handle}
  const ChatHandle({
    required this.sessionId,
    required this.view,
    required this.insertDraft,
    required this.focusComposer,
    this.hasDraft = _noDraft,
    this.openModeMenu,
    this.openModelMenu,
    this.openFind,
  });

  static bool _noDraft() => false;

  /// `sessions.id` of the chat.
  final int sessionId;

  /// The chat as it is now.
  final ChatView view;

  /// Appends text to the composer (after a blank line when it already holds something), moves
  /// the caret to the end and focuses the composer.
  final void Function(String text) insertDraft;

  /// Puts the caret into the composer.
  final VoidCallback focusComposer;

  /// Whether the composer holds something that was not sent.
  final ValueGetter<bool> hasDraft;

  /// Opens the menu of the permission mode, if the chat has one.
  final VoidCallback? openModeMenu;

  /// Opens the menu of the model and its effort, if the chat has one.
  final VoidCallback? openModelMenu;

  /// Opens the search in the feed.
  final VoidCallback? openFind;
}
