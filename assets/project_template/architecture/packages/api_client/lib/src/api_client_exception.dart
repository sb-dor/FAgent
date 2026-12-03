// The failures of the HTTP client: every request that does not end in a decoded 2xx answer throws
// one of these. A 401 or 403 is `$Authorization`, another 4xx or an undecodable answer is
// `$Client` (a 4xx keeps the server's JSON body in `data`), and a 5xx or a failed connection is
// `$Network`.
import 'package:meta/meta.dart';

@immutable
sealed class APIClientException implements Exception {
  const APIClientException();

  /// HTTP status code.
  /// If the request was not sent, this will be 0.
  abstract final int statusCode;

  /// Error code.
  abstract final String code;

  /// Error message.
  abstract final String message;

  /// The source error object.
  abstract final Object? error;

  /// Additional data: the server's decoded error body (a `Map<String, Object?>`) for a 4xx
  /// response that had one, the raw bytes of a body that failed to decode.
  abstract final Object? data;

  @override
  String toString() => message;
}

/// Client exception.
final class APIClientException$Client extends APIClientException {
  const APIClientException$Client({
    required this.code,
    required this.message,
    required this.statusCode,
    this.error,
    this.data,
  });

  @override
  final String code;

  @override
  final String message;

  @override
  final int statusCode;

  @override
  final Object? error;

  @override
  final Object? data;
}

/// Network exception.
final class APIClientException$Network extends APIClientException {
  const APIClientException$Network({
    required this.code,
    required this.message,
    required this.statusCode,
    this.error,
    this.data,
  });

  @override
  final String code;

  @override
  final String message;

  @override
  final int statusCode;

  @override
  final Object? error;

  @override
  final Object? data;
}

/// Authorization exception.
final class APIClientException$Authorization extends APIClientException {
  const APIClientException$Authorization({
    required this.code,
    required this.message,
    required this.statusCode,
    this.error,
    this.data,
  });

  @override
  final String code;

  @override
  final String message;

  @override
  final int statusCode;

  @override
  final Object? error;

  @override
  final Object? data;
}
