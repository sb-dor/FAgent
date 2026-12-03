import 'package:analytics/analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands for the Firebase reporter, which needs a running Firebase.
final class _FirebaseStandIn implements IAnalyticsReporter {
  @override
  Future<void> logEvent(AnalyticsEvent event) async {}

  @override
  Future<void> setUserId(String? id) async {}

  @override
  Future<void> setEnabled(bool enabled) async {}
}

void main() {
  test('Firebase Analytics once Firebase starts', () async {
    final firebase = _FirebaseStandIn();

    final reporter = await createAnalyticsReporter(
      firebasePlatform: true,
      initializeFirebase: () async => null,
      createFirebaseReporter: () => firebase,
    );

    expect(reporter, same(firebase));
  });

  test('falls back to the log reporter when Firebase does not start', () async {
    final reporter = await createAnalyticsReporter(
      firebasePlatform: true,
      // As before `flutterfire configure`.
      initializeFirebase: () async => throw FirebaseException(plugin: 'core', code: 'no-app'),
      createFirebaseReporter: _FirebaseStandIn.new,
    );

    expect(reporter, isA<LogAnalyticsReporter>());
  });

  test(
    'the log reporter where Firebase Analytics does not run, without starting Firebase',
    () async {
      var started = false;

      final reporter = await createAnalyticsReporter(
        firebasePlatform: false,
        initializeFirebase: () async => started = true,
        createFirebaseReporter: _FirebaseStandIn.new,
      );

      expect(reporter, isA<LogAnalyticsReporter>());
      expect(started, isFalse);
    },
  );
}
