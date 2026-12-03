import 'package:analytics/src/analytics_event.dart';
import 'package:analytics/src/analytics_reporter.dart';
import 'package:l/l.dart';

/// {@template log_analytics_reporter}
/// Writes every call to the log and sends nothing: the reporter of a project without an analytics
/// service, and of a platform or a build the service does not run on.
/// {@endtemplate}
final class LogAnalyticsReporter implements IAnalyticsReporter {
  /// {@macro log_analytics_reporter}
  const LogAnalyticsReporter();

  @override
  Future<void> logEvent(AnalyticsEvent event) async =>
      l.d('Analytics | ${event.name} ${event.toParameters()}');

  @override
  Future<void> setUserId(String? id) async =>
      l.d('Analytics | user id ${id == null ? 'cleared' : 'set'}');

  @override
  Future<void> setEnabled(bool enabled) async =>
      l.d('Analytics | collection ${enabled ? 'on' : 'off'}');
}
