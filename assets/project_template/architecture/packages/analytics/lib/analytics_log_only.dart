/// Analytics events and the reporter that writes them to the log. A service (Firebase Analytics,
/// PostHog) is another implementation of `IAnalyticsReporter`. See docs/rules/analytics.md.
library;

export 'src/analytics_event.dart';
export 'src/analytics_reporter.dart';
export 'src/create_analytics_reporter.dart';
export 'src/log_analytics_reporter.dart';
