import 'package:flutter_test/flutter_test.dart';
import 'package:{{package}}/_core/utils/date_util.dart';
import 'package:{{package}}/_core/utils/json_util.dart';

void main() {
  /// [value] as `JsonUtil` reads it.
  DateTime? extracted(Object? value) =>
      JsonUtil.extractDateTimeOrNull(<String, Object?>{'date': value}, 'date');

  test('a number is seconds since the epoch, wherever it is read', () {
    final expected = DateTime.utc(2023, 11, 14, 22, 13, 20);
    expect(fromJsonDateTime(1700000000).toUtc(), expected);
    expect(extracted(1700000000)?.toUtc(), expected);
  });

  test('a string is read the same way in both places', () {
    for (final text in <String>['2026-01-02T03:04:05Z', '2026-01-02T03:04:05+05:00', 'no date']) {
      expect(extracted(text), fromJsonDateTimeOrNull(text), reason: text);
    }
  });

  test('JsonUtil gives null for a value that is no date', () {
    expect(extracted(null), isNull);
    expect(extracted(true), isNull);
  });
}
