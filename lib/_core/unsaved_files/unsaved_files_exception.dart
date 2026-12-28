import 'package:flutter_code_agent/_core/utils/expected_exception.dart';

/// The project has files that are not saved, and what was asked works with the files on the disk.
final class UnsavedFilesException extends ExpectedException {
  /// Creates the exception.
  const UnsavedFilesException();

  @override
  String toString() => 'UnsavedFilesException: save the files of the project first';
}
