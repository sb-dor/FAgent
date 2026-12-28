import 'package:flutter_code_agent/_core/utils/expected_exception.dart';

/// `git`, `gh` or a hook refused; [output] is what they said.
final class GitFailedException extends ExpectedException {
  /// Creates the exception.
  const GitFailedException(this.output);

  /// Both outputs, without colors and without passwords in URLs. Can be empty.
  final String output;

  @override
  String toString() => output;
}

/// The user stopped the command, or the app was closed.
final class GitCancelledException extends ExpectedException {
  /// Creates the exception.
  const GitCancelledException();

  @override
  String toString() => 'GitCancelledException: the command was stopped';
}

/// The branch is not where it was when its commits were shown, so they are not all of them.
final class BranchMovedException extends ExpectedException {
  /// Creates the exception.
  const BranchMovedException();

  @override
  String toString() => 'The branch has moved since its commits were shown';
}
