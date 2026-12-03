import 'package:flutter/foundation.dart';

/// {@template analytics_event}
/// An event the app sends to analytics: a user action, a screen, a result worth counting.
///
/// Each event is its own class that passes its name and parameters to this one, so the name is
/// written once and a missing parameter does not compile:
///
/// ```dart
/// /// The user opened a product's page.
/// final class ProductViewed extends AnalyticsEvent {
///   ProductViewed({required String productId, required bool discounted})
///     : super(
///         'product_viewed',
///         parameters: <AnalyticsParameter<Object>>{
///           StringAnalyticsParameter('product_id', productId),
///           FlagAnalyticsParameter('discounted', discounted),
///         },
///       );
/// }
/// ```
/// {@endtemplate}
@immutable
base class AnalyticsEvent {
  /// {@macro analytics_event}
  const AnalyticsEvent(this.name, {this.parameters = const <AnalyticsParameter<Object>>{}});

  /// 1 to 40 letters, digits and `_`, starting with a letter; never `firebase_`, `google_` or
  /// `ga_`. Some names are reserved by Firebase (`error`, `session_start`, `first_open`, ...).
  final String name;

  /// At most 25, each name as [name], string values up to 100 characters. Parameters compare by
  /// value, so the set is never `const`: build it with `{const StringAnalyticsParameter(...)}`.
  final Set<AnalyticsParameter<Object>> parameters;

  /// The parameters as the service takes them; the limits are checked in debug builds.
  Map<String, Object> toParameters() {
    assert(_isName(name), 'Bad analytics event name: $name');
    final result = <String, Object>{
      for (final parameter in parameters) parameter.name: parameter.sentValue,
    };
    assert(result.length <= 25, '$name: more than 25 parameters');
    assert(
      parameters.every((parameter) => _isName(parameter.name)),
      '$name: a parameter name is not 1-40 letters, digits and _: ${result.keys}',
    );
    assert(
      result.values.every((value) => value is! String || value.length <= 100),
      '$name: a string parameter is longer than 100 characters',
    );
    return result;
  }

  static bool _isName(String value) =>
      _validName.hasMatch(value) && !_reservedPrefix.hasMatch(value);

  static final RegExp _validName = RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,39}$');
  static final RegExp _reservedPrefix = RegExp('^(firebase_|google_|ga_)');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AnalyticsEvent &&
          other.runtimeType == runtimeType &&
          other.name == name &&
          setEquals(other.parameters, parameters);

  @override
  int get hashCode => Object.hash(runtimeType, name, Object.hashAllUnordered(parameters));

  @override
  String toString() => 'AnalyticsEvent($name, ${parameters.join(', ')})';
}

/// {@template analytics_parameter}
/// A parameter of an [AnalyticsEvent]. Firebase Analytics takes strings and numbers only, so these
/// are the kinds there are; a flag is sent as the string `'true'` or `'false'`.
/// {@endtemplate}
@immutable
sealed class AnalyticsParameter<T extends Object> {
  /// {@macro analytics_parameter}
  const AnalyticsParameter(this.name, this.value);

  /// The name of the parameter, as the event's name.
  final String name;

  /// The value of the parameter.
  final T value;

  /// The value as the service takes it.
  Object get sentValue => value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AnalyticsParameter<Object> &&
          other.runtimeType == runtimeType &&
          other.name == name &&
          other.value == value;

  @override
  int get hashCode => Object.hash(runtimeType, name, value);

  @override
  String toString() => '$name: $value';
}

/// {@template string_analytics_parameter}
/// A text parameter: up to 100 characters. Never text the user typed, an email or a name.
/// {@endtemplate}
final class StringAnalyticsParameter extends AnalyticsParameter<String> {
  /// {@macro string_analytics_parameter}
  const StringAnalyticsParameter(super.name, super.value);
}

/// {@template number_analytics_parameter}
/// A number parameter: a count, a price, a duration in milliseconds.
/// {@endtemplate}
final class NumberAnalyticsParameter extends AnalyticsParameter<num> {
  /// {@macro number_analytics_parameter}
  const NumberAnalyticsParameter(super.name, super.value);
}

/// {@template flag_analytics_parameter}
/// A yes-or-no parameter, sent as `'true'` or `'false'`: Firebase Analytics takes no `bool`.
/// {@endtemplate}
final class FlagAnalyticsParameter extends AnalyticsParameter<bool> {
  /// {@macro flag_analytics_parameter}
  const FlagAnalyticsParameter(super.name, super.value);

  @override
  Object get sentValue => value ? 'true' : 'false';
}
