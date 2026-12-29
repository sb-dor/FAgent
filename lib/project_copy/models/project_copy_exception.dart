import 'package:flutter_code_agent/_core/utils/expected_exception.dart';

/// Why a project cannot be copied.
enum NoCopyReason {
  /// It is not in a git repository.
  noGit,

  /// It is not in any commit yet.
  noCommit,
}

/// The project cannot be copied.
final class NoCopyException extends ExpectedException {
  /// Creates the exception.
  const NoCopyException(this.reason);

  /// Why.
  final NoCopyReason reason;

  @override
  String toString() => 'NoCopyException: ${reason.name}';
}

/// The copy was kept, with its chat: there is work in it.
final class CopyHasWorkException extends ExpectedException {
  /// Creates the exception.
  const CopyHasWorkException();

  @override
  String toString() => 'CopyHasWorkException: the copy has changes of its own';
}
