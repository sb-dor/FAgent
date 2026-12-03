import 'package:analytics/src/analytics_event.dart';

/// {@template analytics_reporter}
/// Sends analytics. The app depends on this interface only: a controller or a bloc gets it in its
/// constructor, and the startup step `'Analytics'` decides which implementation it is
/// (`createAnalyticsReporter`).
///
/// No method throws: analytics never breaks what the user is doing, so an implementation logs its
/// own failures.
/// {@endtemplate}
abstract interface class IAnalyticsReporter {
  /// Sends [event].
  Future<void> logEvent(AnalyticsEvent event);

  /// Sets the app's opaque id of the user, or clears it with `null`. Never an email, a phone number
  /// or a name.
  Future<void> setUserId(String? id);

  /// Turns collection on or off: for an app with a consent switch (see "Consent" in
  /// docs/rules/analytics.md).
  Future<void> setEnabled(bool enabled);
}
