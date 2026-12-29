import 'package:flutter_code_agent/_core/utils/expected_exception.dart';
import 'package:meta/meta.dart';

/// {@template copy_contents}
/// What goes with a copy when it is deleted, and what stays.
/// {@endtemplate}
@immutable
final class CopyContents {
  /// {@macro copy_contents}
  const CopyContents({
    this.branch,
    this.head,
    this.uncommitted = 0,
    this.localFiles = 0,
    this.submoduleCommits = 0,
    this.ownCommits = 0,
    this.chats = 0,
    this.isGone = false,
    this.isUnreadable = false,
  });

  /// The branch that is checked out; `null` when a commit is.
  final String? branch;

  /// The last commit; `null` when there is none to be found.
  final String? head;

  /// How many files are not in a commit: they are lost.
  final int uncommitted;

  /// How many files that git ignores, like `.env`, are not as in the project: they are lost.
  final int localFiles;

  /// How many commits in submodules are nowhere else: they are lost.
  final int submoduleCommits;

  /// How many commits no other branch, tag or remote has. They stay, on [branch] or on a new one.
  final int ownCommits;

  /// How many chats work in it: they are deleted too.
  final int chats;

  /// Its folder was deleted by somebody else.
  final bool isGone;

  /// Git cannot read it: nobody knows what is in it.
  final bool isUnreadable;

  /// Something is lost, as far as anybody knows.
  bool get losesWork => uncommitted > 0 || localFiles > 0 || submoduleCommits > 0 || isUnreadable;

  @override
  bool operator ==(Object other) =>
      other is CopyContents &&
      other.branch == branch &&
      other.head == head &&
      other.uncommitted == uncommitted &&
      other.localFiles == localFiles &&
      other.submoduleCommits == submoduleCommits &&
      other.ownCommits == ownCommits &&
      other.chats == chats &&
      other.isGone == isGone &&
      other.isUnreadable == isUnreadable;

  @override
  int get hashCode => Object.hash(
    branch,
    head,
    uncommitted,
    localFiles,
    submoduleCommits,
    ownCommits,
    chats,
    isGone,
    isUnreadable,
  );
}

/// The copies are not as they were when the user was asked, so nothing was deleted.
final class CopyChangedException extends ExpectedException {
  /// Creates the exception.
  const CopyChangedException();

  @override
  String toString() => 'CopyChangedException: the copy has changed since the question';
}
