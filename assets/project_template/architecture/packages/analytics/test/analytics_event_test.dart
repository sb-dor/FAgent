import 'package:analytics/analytics.dart';
import 'package:flutter_test/flutter_test.dart';

/// An event as the app writes one.
final class _ProductViewed extends AnalyticsEvent {
  _ProductViewed({required String productId, required int price, required bool discounted})
    : super(
        'product_viewed',
        parameters: <AnalyticsParameter<Object>>{
          StringAnalyticsParameter('product_id', productId),
          NumberAnalyticsParameter('price', price),
          FlagAnalyticsParameter('discounted', discounted),
        },
      );
}

void main() {
  test('toParameters sends strings and numbers, and a flag as text', () {
    expect(
      _ProductViewed(productId: 'p1', price: 120, discounted: true).toParameters(),
      <String, Object>{'product_id': 'p1', 'price': 120, 'discounted': 'true'},
    );
    expect(
      _ProductViewed(productId: 'p1', price: 120, discounted: false).toParameters()['discounted'],
      'false',
    );
  });

  test('an event without parameters has none', () {
    expect(const AnalyticsEvent('app_opened').toParameters(), isEmpty);
  });

  test('two events with the same name and parameters are equal', () {
    expect(
      _ProductViewed(productId: 'p1', price: 120, discounted: true),
      _ProductViewed(productId: 'p1', price: 120, discounted: true),
    );
    expect(
      _ProductViewed(productId: 'p1', price: 120, discounted: true),
      isNot(_ProductViewed(productId: 'p2', price: 120, discounted: true)),
    );
  });

  group('debug builds check the limits of Firebase Analytics', () {
    test('a name with a space or a reserved prefix', () {
      expect(() => const AnalyticsEvent('product viewed').toParameters(), throwsAssertionError);
      expect(() => const AnalyticsEvent('firebase_open').toParameters(), throwsAssertionError);
    });

    test('more than 25 parameters', () {
      final event = AnalyticsEvent(
        'many',
        parameters: <AnalyticsParameter<Object>>{
          for (var i = 0; i < 26; i++) NumberAnalyticsParameter('p$i', i),
        },
      );
      expect(event.toParameters, throwsAssertionError);
    });

    test('a string longer than 100 characters', () {
      final event = AnalyticsEvent(
        'long',
        parameters: <AnalyticsParameter<Object>>{StringAnalyticsParameter('text', 'x' * 101)},
      );
      expect(event.toParameters, throwsAssertionError);
    });
  });
}
