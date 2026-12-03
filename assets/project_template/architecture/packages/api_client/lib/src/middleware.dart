// The middleware chain of the HTTP client: a handler takes a request and returns the decoded
// response, a middleware wraps a handler in another one (the token, retries, logging), and
// `ApiClientMiddlewareWrapper` builds a small middleware from callbacks. The request and the
// response the handlers pass along are here too.
import 'package:http/http.dart' as http;

/// A function that takes an [APIClientRequest] and returns an [APIClientResponse].
/// The [context] parameter is a map that can be used to store data that should be available to all middleware.
typedef ApiClientHandler = Future<APIClientResponse> Function(
  APIClientRequest request,
  Map<String, Object?> context,
);

/// A function that takes a [ApiClientHandler] and returns a [ApiClientHandler].
typedef ApiClientMiddleware = ApiClientHandler Function(ApiClientHandler innerHandler);

/// A wrapper for [ApiClientMiddleware] that allows for optional handlers.
extension type ApiClientMiddlewareWrapper._(ApiClientMiddleware _fn) {
  /// Creates a new [ApiClientMiddleware] from the given callbacks.
  factory ApiClientMiddlewareWrapper({
    Future<void> Function(APIClientRequest request, Map<String, Object?> context)? onRequest,
    Future<void> Function(APIClientResponse response, Map<String, Object?> context)? onResponse,
    Future<void> Function(Object error, StackTrace stackTrace, Map<String, Object?> context)?
    onError,
  }) => ApiClientMiddlewareWrapper._(
    (innerHandler) => (request, context) async {
      await onRequest?.call(request, context);
      try {
        final response = await innerHandler(request, context);
        await onResponse?.call(response, context);
        return response;
      } on Object catch (error, stackTrace) {
        await onError?.call(error, stackTrace, context);
        rethrow;
      }
    },
  );

  /// Merges the given [middlewares] into a single [ApiClientMiddleware].
  factory ApiClientMiddlewareWrapper.merge(List<ApiClientMiddleware> middlewares) =>
      ApiClientMiddlewareWrapper._(
        middlewares.length == 1
            ? middlewares.single
            : (handler) =>
                  middlewares.reversed.fold(handler, (handler, middleware) => middleware(handler)),
      );

  /// Call the wrapped [ApiClientMiddleware] with the given [innerHandler].
  ApiClientHandler call(ApiClientHandler innerHandler) => _fn(innerHandler);
}

/// An HTTP request with a JSON-encoded body.
extension type APIClientRequest(http.BaseRequest _request) implements http.BaseRequest {}

/// An HTTP response with a JSON-encoded body.
final class APIClientResponse {
  /// Create a new HTTP response with a JSON-encoded body.
  APIClientResponse.json(
    this.body, {
    required this.statusCode,
    required this.headers,
    required this.contentLength,
    required this.persistentConnection,
    required this.request,
  });

  final int statusCode;

  final Map<String, String> headers;

  final int contentLength;

  final Map<String, Object?> body;

  final bool persistentConnection;

  final APIClientRequest request;
}
