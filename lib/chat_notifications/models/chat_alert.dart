import 'package:meta/meta.dart';

/// What a chat wants to tell the user.
enum ChatAlertKind {
  /// The agent finished its turn.
  finished,

  /// The agent waits for a permission.
  permission,

  /// The agent waits for an answer to its question.
  question,

  /// The agent stopped with a problem.
  failed,

  /// The agent needs the user to sign in.
  needsAuth,
}

/// {@template chat_alert}
/// One thing a chat tells the user while the app is in the background.
/// {@endtemplate}
@immutable
final class ChatAlert {
  /// {@macro chat_alert}
  const ChatAlert({required this.sessionId, required this.kind, this.title = '', this.text});

  /// The chat.
  final int sessionId;

  /// What happened.
  final ChatAlertKind kind;

  /// Title of the chat; empty for one without a title.
  final String title;

  /// What the agent asks or why it stopped, in one line; `null` when it did not say.
  final String? text;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChatAlert &&
          other.sessionId == sessionId &&
          other.kind == kind &&
          other.title == title &&
          other.text == text;

  @override
  int get hashCode => Object.hash(sessionId, kind, title, text);

  @override
  String toString() => 'ChatAlert($sessionId, ${kind.name}, $title, $text)';
}
