import 'package:analytics/src/analytics_reporter.dart';
import 'package:analytics/src/log_analytics_reporter.dart';

/// The reporter of the app: the log. A service is another `IAnalyticsReporter` made here (see
/// docs/rules/analytics.md).
Future<IAnalyticsReporter> createAnalyticsReporter() async => const LogAnalyticsReporter();
