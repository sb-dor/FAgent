/// Why the running app could not be looked at or touched, for the agent.
final class HandsFailure implements Exception {
  /// Creates the failure.
  const HandsFailure(this.message);

  /// What went wrong and what to do about it, in English.
  final String message;

  @override
  String toString() => message;
}
