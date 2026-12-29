// ignore_for_file: avoid_classes_with_only_static_members

import 'dart:convert';

import 'package:intl/intl.dart' as intl;
import 'package:meta/meta.dart';

/// Converts between a [DateTime] and an ISO 8601 [String] in hand-written `toJson`/`fromJson`
/// (docs/rules/architecture.md: models are parsed by hand, without `json_serializable`).
const DateTimeJsonCodec dateTimeJsonCodec = DateTimeJsonCodec();

/// Convert a [DateTime] to a JSON value.
String toJsonDateTime(DateTime value) => dateTimeJsonCodec.toJson(value);

/// Convert a [DateTime] to a JSON value or return `null` if the value is `null`.
String? toJsonDateTimeOrNull(DateTime? value) =>
    value == null ? null : dateTimeJsonCodec.toJson(value);

/// Restore the [DateTime] from a JSON value.
DateTime fromJsonDateTime(Object json) =>
    fromJsonDateTimeOrNull(json) ??
    (throw ArgumentError.value(json, 'json', 'Invalid DateTime value'));

/// Restore the [DateTime] from a JSON value or return `null` if the value is `null`.
///
/// A number is seconds since the epoch, as servers and JWTs send it. This is the one place that
/// decides it (`JsonUtil` reads dates here too): change it here for an API that sends milliseconds.
DateTime? fromJsonDateTimeOrNull(Object? json) => switch (json) {
  // As [DateTimeFromJsonDecoder]: UTC for a `Z` suffix, local time for an offset.
  String s => switch (DateTime.tryParse(s)) {
    null => null,
    final DateTime dateTime => s.endsWith('Z') ? dateTime.toUtc() : dateTime.toLocal(),
  },
  null => null,
  int seconds => DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
  DateTime dt => dt,
  _ => throw ArgumentError.value(json, 'json', 'Invalid DateTime value'),
};

/// A [Converter] that converts between a [DateTime] and a [String] in the
/// ISO 8601 format.
///
/// You should prefer using this codec instead of [DateTime.toIso8601String].
class DateTimeJsonCodec extends Codec<DateTime, String> {
  @literal
  const DateTimeJsonCodec();

  @override
  Converter<DateTime, String> get encoder => const DateTimeToJsonEncoder();

  @override
  Converter<String, DateTime> get decoder => const DateTimeFromJsonDecoder();

  /// Converts [object] to its JSON value.
  String toJson(DateTime object) => encoder.convert(object);

  /// Restores the [DateTime] from its JSON value.
  DateTime fromJson(String json) => decoder.convert(json);
}

/// A [DateTime] -> [String] converter.
class DateTimeToJsonEncoder extends Converter<DateTime, String> {
  @literal
  const DateTimeToJsonEncoder();

  @override
  String convert(DateTime input) =>
      input.isUtc ? input.toUtcIso8601String() : input.toLocalIso8601String();
}

/// A [String] -> [DateTime] converter.
class DateTimeFromJsonDecoder extends Converter<String, DateTime> {
  @literal
  const DateTimeFromJsonDecoder();

  @override
  DateTime convert(String input) {
    final dateTime = DateTime.parse(input);
    return input.endsWith('Z') ? dateTime.toUtc() : dateTime.toLocal();
  }
}

/// Extension methods for the DateTime class.
extension DateTimeExtension on DateTime {
  static final intl.DateFormat _isoFormat = intl.DateFormat("yyyy-MM-dd'T'HH:mm:ss");

  /// Format date
  String format({intl.DateFormat? format}) {
    if (format != null) return format.format(this);
    final now = DateTime.now();
    final today = now.copyWith(hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0);
    if (isAfter(today)) return intl.DateFormat.Hms().format(this);
    if (isAfter(today.subtract(const Duration(days: 7)))) {
      return intl.DateFormat(intl.DateFormat.WEEKDAY).format(this);
    }
    return intl.DateFormat.yMd().format(this);
  }

  /// Returns a DateTime representation as a String in the UTC timezone.
  String toUtcIso8601String() => '${_isoFormat.format(toUtc())}Z';

  /// Returns a DateTime representation as a String in the local timezone.
  String toLocalIso8601String() {
    final dateTime = toLocal();
    final tz = dateTime.timeZoneOffset;

    final buffer = StringBuffer()
      ..write(_isoFormat.format(dateTime))
      ..write(tz.isNegative ? '-' : '+')
      ..write(tz.inHours.abs().toString().padLeft(2, '0'))
      ..write(':')
      ..write((tz.inMinutes.abs() % 60).toString().padLeft(2, '0'));

    return buffer.toString();
  }
}
