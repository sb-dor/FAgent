import 'package:analytics/src/analytics_reporter.dart';
import 'package:analytics/src/firebase_analytics_reporter.dart';
import 'package:analytics/src/log_analytics_reporter.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:l/l.dart';

/// Whether `firebase_analytics` runs here: Android, iOS, macOS and the web.
bool get _firebasePlatform =>
    kIsWeb ||
    switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS || TargetPlatform.macOS => true,
      TargetPlatform.fuchsia || TargetPlatform.linux || TargetPlatform.windows => false,
    };

/// The reporter of the app: Firebase Analytics on Android, iOS, macOS and the web once Firebase
/// starts, the log elsewhere.
///
/// Firebase starts here. Until `flutterfire configure` has connected the project it fails, and the
/// events go to the log; on the web it starts only with `DefaultFirebaseOptions.currentPlatform`
/// (see docs/rules/analytics.md). A second `Firebase.initializeApp()` (the crash reporter's) returns
/// the app that is already running. [firebasePlatform], [initializeFirebase] and
/// [createFirebaseReporter] replace the platform check, `Firebase.initializeApp` and the reporter
/// in tests.
Future<IAnalyticsReporter> createAnalyticsReporter({
  @visibleForTesting bool? firebasePlatform,
  @visibleForTesting Future<Object?> Function() initializeFirebase = Firebase.initializeApp,
  @visibleForTesting
  IAnalyticsReporter Function() createFirebaseReporter = FirebaseAnalyticsReporter.new,
}) async {
  if (!(firebasePlatform ?? _firebasePlatform)) return const LogAnalyticsReporter();
  try {
    await initializeFirebase();
  } on Exception catch (error, stackTrace) {
    l.w('Analytics | Firebase is not configured, events go to the log: $error', stackTrace);
    return const LogAnalyticsReporter();
  }
  return createFirebaseReporter();
}
