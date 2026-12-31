import 'package:flutter_code_agent/_core/utils/expected_exception.dart';

/// The folder was left alone: a command the user started from a chat still runs there.
final class CommandRunningException extends ExpectedException {
  /// Creates the exception.
  const CommandRunningException();

  @override
  String toString() => 'CommandRunningException: a command of a chat still runs here';
}
