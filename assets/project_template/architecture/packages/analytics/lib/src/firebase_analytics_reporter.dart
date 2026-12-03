import 'package:analytics/src/analytics_event.dart';
import 'package:analytics/src/analytics_reporter.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:l/l.dart';

/// {@template firebase_analytics_reporter}
/// Sends analytics to Firebase Analytics, after writing each call to the log. The only code of the
/// app that names `FirebaseAnalytics`. A failed call goes to the log as a warning and is not
/// thrown: analytics never breaks what the user is doing.
///
/// `Firebase.initializeApp` must have succeeded before it is made (`createAnalyticsReporter`).
/// {@endtemplate}
final class FirebaseAnalyticsReporter implements IAnalyticsReporter {
  /// {@macro firebase_analytics_reporter}
  ///
  /// On [analytics], the default instance unless a test gives one.
  FirebaseAnalyticsReporter({FirebaseAnalytics? analytics}) : _analytics = analytics;

  final FirebaseAnalytics? _analytics;

  FirebaseAnalytics get _instance => _analytics ?? FirebaseAnalytics.instance;

  @override
  Future<void> logEvent(AnalyticsEvent event) async {
    final parameters = event.toParameters();
    l.d('Analytics | ${event.name} $parameters');
    await _guard(
      'logEvent ${event.name}',
      () =>
          _instance.logEvent(name: event.name, parameters: parameters.isEmpty ? null : parameters),
    );
  }

  @override
  Future<void> setUserId(String? id) async {
    l.d('Analytics | user id ${id == null ? 'cleared' : 'set'}');
    await _guard('setUserId', () => _instance.setUserId(id: id));
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    l.d('Analytics | collection ${enabled ? 'on' : 'off'}');
    await _guard('setEnabled', () => _instance.setAnalyticsCollectionEnabled(enabled));
  }

  /// Runs [call]; its failure goes to the log.
  Future<void> _guard(String what, Future<void> Function() call) async {
    try {
      await call();
    } on Object catch (error, stackTrace) {
      l.w('Analytics | $what failed: $error', stackTrace);
    }
  }
}
