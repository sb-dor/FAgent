import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

/// {@template copy_merge}
/// What merging a copy into its project would do, and what is in the way of it.
/// {@endtemplate}
@immutable
final class CopyMerge {
  /// {@macro copy_merge}
  const CopyMerge({
    required this.branch,
    required this.into,
    required this.head,
    required this.intoHead,
    this.subjects = const <String>[],
    this.count = 0,
    this.uncommitted = 0,
    this.conflicts = const <String>[],
    this.inTheWay = const <String>[],
  });

  /// The branch of the copy; `null` when a commit is checked out there.
  final String? branch;

  /// The branch that is checked out in the project; `null` when a commit is.
  final String? into;

  /// The last commit of the copy.
  final String head;

  /// The last commit of the project.
  final String intoHead;

  /// The first lines of the commits to merge, the newest first; at most `GitChanges.maxSubjects`.
  final List<String> subjects;

  /// How many commits there are to merge.
  final int count;

  /// How many files of the copy are not in a commit.
  final int uncommitted;

  /// The files both sides changed in the same place.
  final List<String> conflicts;

  /// The files the merge would change that have uncommitted changes in the project.
  final List<String> inTheWay;

  /// There are commits to merge, and a branch for them.
  bool get hasWork => count > 0 && branch != null && into != null;

  /// Nothing is in the way.
  bool get isReady => hasWork && uncommitted == 0 && conflicts.isEmpty && inTheWay.isEmpty;

  static const ListEquality<String> _list = ListEquality<String>();

  @override
  bool operator ==(Object other) =>
      other is CopyMerge &&
      other.branch == branch &&
      other.into == into &&
      other.head == head &&
      other.intoHead == intoHead &&
      _list.equals(other.subjects, subjects) &&
      other.count == count &&
      other.uncommitted == uncommitted &&
      _list.equals(other.conflicts, conflicts) &&
      _list.equals(other.inTheWay, inTheWay);

  @override
  int get hashCode => Object.hash(
    branch,
    into,
    head,
    intoHead,
    _list.hash(subjects),
    count,
    uncommitted,
    _list.hash(conflicts),
    _list.hash(inTheWay),
  );
}
