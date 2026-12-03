// What every HTTP client of the app shares, whatever sends the bytes: it joins the base URL with
// the path and the query, encodes the JSON body, runs the middlewares in order, and inside them
// sends the request, maps the status code or the socket error to an [APIClientException] and
// decodes the JSON answer. A subclass only sends ([ApiClientBase.send]) and closes.
import 'dart:async';
import 'dart:convert';

import 'package:api_client/src/api_client.dart';
import 'package:api_client/src/api_client_exception.dart';
import 'package:api_client/src/middleware.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// {@template api_client_base}
/// The base of an [ApiClient]: the URL, the JSON body, the middlewares, the status-code mapping and
/// the decoding. A subclass implements [send] and [close].
/// {@endtemplate}
abstract base class ApiClientBase implements ApiClient {
  /// {@macro api_client_base}
  ApiClientBase({required String baseUrl, Iterable<ApiClientMiddleware>? middlewares})
    : _baseUrl = Uri.parse(
        baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl,
      ),
      assert(!baseUrl.endsWith('//'), 'Invalid base URL.') {
    // The middlewares wrap the handler that sends: the first one is the outermost, and every one
    // sees the exceptions the handler maps.
    _handler = ApiClientMiddlewareWrapper.merge([
      /* default middlewares before custom middlewares */
      ...?middlewares,
      /* default middlewares after custom middlewares */
    ]).call(_handle);
  }

  final Uri _baseUrl;

  late final ApiClientHandler _handler;

  /// Sends [request] and returns the answer as it comes. It throws when the request cannot be
  /// sent; the caller maps that and every status code to an [APIClientException].
  @protected
  Future<http.StreamedResponse> send(http.BaseRequest request);

  @override
  Future<APIClientResponse> get(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
  }) => _send('GET', path, query: query, headers: headers);

  @override
  Future<APIClientResponse> post(
    String path, {
    Map<String, String>? headers,
    Map<String, Object?>? body,
  }) => _send('POST', path, headers: headers, body: body);

  @override
  Future<APIClientResponse> put(
    String path, {
    Map<String, String>? headers,
    Map<String, Object?>? body,
  }) => _send('PUT', path, headers: headers, body: body);

  @override
  Future<APIClientResponse> patch(
    String path, {
    Map<String, String>? headers,
    Map<String, Object?>? body,
  }) => _send('PATCH', path, headers: headers, body: body);

  @override
  Future<APIClientResponse> delete(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
    Map<String, Object?>? body,
  }) => _send('DELETE', path, query: query, headers: headers, body: body);

  /// Builds a request with a JSON body and passes it through the middlewares.
  Future<APIClientResponse> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
    Map<String, Object?>? body,
  }) {
    final request = http.Request(method, _mergePath(_baseUrl, path, query))..maxRedirects = 5;
    request.headers['Accept'] = 'application/json';
    if (headers != null) request.headers.addAll(headers);
    if (body != null) {
      // Setting `bodyBytes` sets the content length too; a `Request` throws if it is set directly.
      request
        ..headers['Content-Type'] = 'application/json; charset=UTF-8'
        ..bodyBytes = const JsonEncoder().fuse(const Utf8Encoder()).convert(body);
    }
    return _handler(APIClientRequest(request), <String, Object?>{});
  }

  /// Merges the given [path] with the base URL.
  static Uri _mergePath(Uri base, String path, [Map<String, String>? query]) {
    final Uri url;
    if (path.startsWith('http')) {
      url = Uri.parse(path);
    } else {
      var method = path;
      while (method.startsWith('/')) method = method.substring(1);
      url = base.replace(path: '${base.path}/$method');
    }
    return query == null || query.isEmpty
        ? url
        : url.replace(queryParameters: <String, String>{...url.queryParameters, ...query});
  }

  /// The innermost handler: sends [request], maps a failure to an [APIClientException] and decodes
  /// the answer.
  Future<APIClientResponse> _handle(APIClientRequest request, Map<String, Object?> context) {
    final completer = Completer<APIClientResponse>();
    // Handle top level errors.
    runZonedGuarded<void>(
      () async {
        assert(request.url.scheme.startsWith('http'), 'Invalid URL: ${request.url}');

        // Send a base request.
        final http.StreamedResponse streamedResponse;
        try {
          streamedResponse = await send(request);
        } on Object catch (error, stackTrace) {
          _throwError(
            completer,
            APIClientException$Network(
              code: 'network_error',
              message: 'Failed to send request due to a network error.',
              statusCode: 0,
              error: error,
              data: null,
            ),
            stackTrace,
          );
          return;
        }

        // Check response.
        int statusCode;
        try {
          statusCode = streamedResponse.statusCode;
          // The server's error body (`{"code": "email_taken", "message": "..."}`) goes into the
          // exception's `data`, so a data provider can map the code to the app's exception.
          final errorBody = statusCode > 399 && statusCode < 500
              ? await _readErrorBody(streamedResponse)
              : null;
          switch (statusCode) {
            case > 499:
              throw APIClientException$Network(
                code: 'internal_server_error',
                message: 'Internal server error.',
                statusCode: statusCode,
                error: null,
                data: null,
              );
            case 401 || 403:
              throw APIClientException$Authorization(
                code: 'unauthorized_error',
                message: 'User is not authorized.',
                statusCode: statusCode,
                error: null,
                data: errorBody,
              );
            case > 399:
              throw APIClientException$Client(
                code: 'bad_request_error',
                message: 'Bad request.',
                statusCode: statusCode,
                error: null,
                data: errorBody,
              );
            case > 299:
              throw APIClientException$Client(
                code: 'redirection_error',
                message: 'Request was redirected.',
                statusCode: statusCode,
                error: null,
                data: null,
              );
            default:
              break;
          }
        } on Object catch (error, stackTrace) {
          _throwError(completer, error, stackTrace);
          return;
        }

        // Read the response stream. A chunked or compressed response has no content length, so
        // the body is read whenever the length is unknown, and its type is checked once it is
        // known not to be empty.
        int contentLength;
        Uint8List bytes;
        try {
          bytes = streamedResponse.contentLength == 0
              ? Uint8List(0)
              : await streamedResponse.stream.toBytes();
          contentLength = bytes.length;
          final contentType = streamedResponse.headers['content-type']?.toLowerCase() ?? '';
          if (bytes.isNotEmpty && !contentType.contains('application/json')) {
            _throwError(
              completer,
              APIClientException$Client(
                code: 'invalid_content_type_error',
                message: 'Response content type is not application/json.',
                statusCode: statusCode,
                error: null,
                data: null,
              ),
              StackTrace.current,
            );
            return;
          }
        } on Object catch (error, stackTrace) {
          _throwError(
            completer,
            APIClientException$Network(
              code: 'body_stream_error',
              message: 'Failed to read response stream.',
              statusCode: streamedResponse.statusCode,
              error: error,
              data: null,
            ),
            stackTrace,
          );
          return;
        }

        // Decode the response: a large body in another isolate, so the UI does not stutter.
        APIClientResponse response;
        try {
          final body = switch (bytes.length) {
            0 => <String, Object?>{},
            > 1000 => await compute(_decodeJson, bytes),
            _ => _decodeJson(bytes),
          };
          response = APIClientResponse.json(
            body,
            statusCode: streamedResponse.statusCode,
            headers: streamedResponse.headers,
            contentLength: contentLength,
            persistentConnection: streamedResponse.persistentConnection,
            request: request,
          );
        } on Object catch (error, stackTrace) {
          _throwError(
            completer,
            APIClientException$Client(
              code: 'decoding_error',
              message: 'Failed to decode response.',
              statusCode: streamedResponse.statusCode,
              error: error,
              data: bytes,
            ),
            stackTrace,
          );
          return;
        }

        // Complete the completer.
        if (!completer.isCompleted) completer.complete(response);
      },
      (error, stackTrace) {
        _throwError(completer, error, stackTrace);
      },
    );
    return completer.future;
  }
}

/// Fails [completer] with [error], as an [APIClientException], unless it is already completed.
void _throwError(Completer<APIClientResponse> completer, Object error, StackTrace stackTrace) {
  if (completer.isCompleted)
    return;
  else if (error is APIClientException)
    completer.completeError(error, stackTrace);
  else
    completer.completeError(
      APIClientException$Client(
        code: 'unknown_error',
        message: 'Unknown error.',
        statusCode: 0,
        error: error,
        data: null,
      ),
      stackTrace,
    );
}

/// The JSON object in [bytes]; throws when they are not one. Top-level, so `compute` can run it in
/// another isolate.
Map<String, Object?> _decodeJson(Uint8List bytes) => const Utf8Decoder()
    .fuse(const JsonDecoder())
    .cast<Object?, Map<String, Object?>>()
    .convert(bytes);

/// The JSON body of an error response, or `null` when it is empty, not JSON or unreadable.
Future<Map<String, Object?>?> _readErrorBody(http.StreamedResponse response) async {
  try {
    final contentType = response.headers['content-type']?.toLowerCase() ?? '';
    if (!contentType.contains('application/json')) return null;
    final bytes = await response.stream.toBytes();
    return bytes.isEmpty ? null : _decodeJson(bytes);
  } on Object {
    return null;
  }
}
