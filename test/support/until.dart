import 'package:flutter_test/flutter_test.dart';

/// Waits until [condition] holds, up to [limit]; for a test that would otherwise guess how long the
/// work takes on a busy machine.
Future<void> until(
  bool Function() condition, {
  Duration limit = const Duration(seconds: 10),
}) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > limit) fail('The condition was not met in ${limit.inSeconds} s');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
