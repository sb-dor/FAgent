import 'package:analytics/analytics.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Firebase Analytics without the platform: records what it was given.
final class _FakeAnalytics extends Fake implements FirebaseAnalytics {
  /// The name of every event sent.
  final List<String> names = <String>[];

  /// The parameters of every event sent.
  final List<Map<String, Object>?> parameters = <Map<String, Object>?>[];

  /// Every user id set.
  final List<String?> userIds = <String?>[];

  /// Every collection switch.
  final List<bool> collection = <bool>[];

  /// Every call fails, as on a device without Google Play services.
  bool fail = false;

  @override
  Future<void> logEvent({
    required String name,
    Map<String, Object>? parameters,
    List<AnalyticsEventItem>? items,
    AnalyticsCallOptions? callOptions,
  }) async {
    if (fail) throw PlatformException(code: 'unavailable');
    names.add(name);
    this.parameters.add(parameters);
  }

  @override
  Future<void> setUserId({String? id, AnalyticsCallOptions? callOptions}) async {
    if (fail) throw PlatformException(code: 'unavailable');
    userIds.add(id);
  }

  @override
  Future<void> setAnalyticsCollectionEnabled(bool enabled) async {
    if (fail) throw PlatformException(code: 'unavailable');
    collection.add(enabled);
  }
}

void main() {
  late _FakeAnalytics firebase;
  late FirebaseAnalyticsReporter reporter;

  setUp(() {
    firebase = _FakeAnalytics();
    reporter = FirebaseAnalyticsReporter(analytics: firebase);
  });

  test('logEvent sends the name and the parameters', () async {
    await reporter.logEvent(
      AnalyticsEvent(
        'product_viewed',
        parameters: <AnalyticsParameter<Object>>{
          const StringAnalyticsParameter('product_id', 'p1'),
          const FlagAnalyticsParameter('discounted', true),
        },
      ),
    );

    expect(firebase.names, <String>['product_viewed']);
    expect(firebase.parameters, <Map<String, Object>?>[
      <String, Object>{'product_id': 'p1', 'discounted': 'true'},
    ]);
  });

  test('an event without parameters sends none', () async {
    await reporter.logEvent(const AnalyticsEvent('app_opened'));

    expect(firebase.names, <String>['app_opened']);
    expect(firebase.parameters, <Map<String, Object>?>[null]);
  });

  test('setUserId and setEnabled reach Firebase', () async {
    await reporter.setUserId('u1');
    await reporter.setUserId(null);
    await reporter.setEnabled(false);

    expect(firebase.userIds, <String?>['u1', null]);
    expect(firebase.collection, <bool>[false]);
  });

  test('a failing Firebase is logged, never thrown to the caller', () async {
    firebase.fail = true;

    await expectLater(reporter.logEvent(const AnalyticsEvent('app_opened')), completes);
    await expectLater(reporter.setUserId('u1'), completes);
    await expectLater(reporter.setEnabled(true), completes);
  });
}
