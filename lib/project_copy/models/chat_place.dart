import 'package:flutter_code_agent/project_copy/models/project_copy_exception.dart';
import 'package:meta/meta.dart';

/// What is being done to the copy of a chat.
enum CopyWork {
  /// It is being made.
  making,

  /// It is being removed: the chat goes back to its project.
  removing,
}

/// {@template chat_place}
/// Where a chat works: in its project, or in a copy of it.
/// {@endtemplate}
@immutable
final class ChatPlace {
  /// {@macro chat_place}
  const ChatPlace({
    this.isCopy = false,
    this.isGone = false,
    this.branch,
    this.work,
    this.uncommitted = 0,
    this.noCopy,
    this.error,
    this.warning,
  });

  /// It works in a copy.
  final bool isCopy;

  /// Its copy is not there any more: the chat can only be read or deleted.
  final bool isGone;

  /// The branch that is checked out there; `null` when a commit is, or outside git.
  final String? branch;

  /// What is being done to the copy: the chat takes no message meanwhile.
  final CopyWork? work;

  /// The files of the project that are not in a commit, and would not be in a copy.
  final int uncommitted;

  /// Why the project cannot be copied; `null` when it can.
  final NoCopyReason? noCopy;

  /// What went wrong the last time the user changed the place.
  final Object? error;

  /// What `flutter pub get` said when it failed in the copy.
  final String? warning;

  @override
  bool operator ==(Object other) =>
      other is ChatPlace &&
      other.isCopy == isCopy &&
      other.isGone == isGone &&
      other.branch == branch &&
      other.work == work &&
      other.uncommitted == uncommitted &&
      other.noCopy == noCopy &&
      other.error == error &&
      other.warning == warning;

  @override
  int get hashCode =>
      Object.hash(isCopy, isGone, branch, work, uncommitted, noCopy, error, warning);
}
