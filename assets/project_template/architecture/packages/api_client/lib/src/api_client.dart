// The HTTP client of the app (PlugFox's template), as the code that uses it sees it: one instance,
// an `ApiClientHttp` created in `initialize_dependencies.dart` with the base URL and the
// middlewares (authentication, retry, logging), is passed to every data provider. It returns the
// decoded JSON body, and every failure leaves it as an `APIClientException`: data providers map
// the server's codes in `APIClientException.data` to the app's own exceptions (see
// docs/rules/repositories.md).
import 'package:api_client/src/middleware.dart';

/// {@template api_client}
/// An HTTP client that sends requests to a REST API and returns the decoded JSON answers.
/// {@endtemplate}
abstract interface class ApiClient {
  /// Sends a GET request to the given [path], with [query] added to the URL.
  Future<APIClientResponse> get(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
  });

  /// Sends a POST request to the given [path].
  Future<APIClientResponse> post(
    String path, {
    Map<String, String>? headers,
    Map<String, Object?>? body,
  });

  /// Sends a PUT request to the given [path].
  Future<APIClientResponse> put(
    String path, {
    Map<String, String>? headers,
    Map<String, Object?>? body,
  });

  /// Sends a PATCH request to the given [path].
  Future<APIClientResponse> patch(
    String path, {
    Map<String, String>? headers,
    Map<String, Object?>? body,
  });

  /// Sends a DELETE request to the given [path], with [query] added to the URL.
  Future<APIClientResponse> delete(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
    Map<String, Object?>? body,
  });

  /// Closes the connections. Call it in `$disposeApp`; the client is unusable afterwards.
  void close();
}
