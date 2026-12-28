import 'package:flutter_code_agent/_core/utils/expected_exception.dart';

/// Files were not restored: the project has files that are not saved.
final class UnsavedFilesException extends ExpectedException {
  /// Creates the exception.
  const UnsavedFilesException();

  @override
  String toString() => 'UnsavedFilesException: save the files of the project first';
}

/// Files were not restored: some of them changed after the list was made.
final class FilesChangedException extends ExpectedException {
  /// Creates the exception for [paths].
  const FilesChangedException(this.paths);

  /// The files that changed.
  final List<String> paths;

  @override
  String toString() => 'FilesChangedException: ${paths.join(', ')}';
}

/// The snapshots of the turn are no longer kept.
final class SnapshotsGoneException extends ExpectedException {
  /// Creates the exception.
  const SnapshotsGoneException();

  @override
  String toString() => 'SnapshotsGoneException: the snapshots are no longer kept';
}
