// The HTTP client against `MockClient`: how it builds a request, how it decodes an answer, which
// exception each failure becomes, and that the middlewares wrap it in order and see those
// exceptions.
import 'dart:convert';

import 'package:api_client/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A JSON response with [status] and [body].
http.Response _json(Object? body, {int status = 200}) => http.Response(
  jsonEncode(body),
  status,
  headers: const <String, String>{'content-type': 'application/json'},
);

/// A sent request cannot be sent again: a retry sends a copy.
APIClientRequest _copy(APIClientRequest request) {
  if (request case final http.Request sent) {
    return APIClientRequest(
      http.Request(sent.method, sent.url)
        ..headers.addAll(sent.headers)
        ..bodyBytes = sent.bodyBytes,
    );
  }
  throw StateError('Cannot resend a ${request.runtimeType}');
}

void main() {
  group('ApiClientHttp', () {
    test('joins the base URL, the path and the query', () async {
      late Uri url;
      final client = ApiClientHttp(
        baseUrl: 'https://api.test/v1/',
        client: MockClient((request) async {
          url = request.url;
          return _json(<String, Object?>{});
        }),
      );
      addTearDown(client.close);

      await client.get('/items', query: const <String, String>{'q': 'a b'});

      expect(url.toString(), 'https://api.test/v1/items?q=a+b');
    });

    test('sends a JSON body and decodes a JSON response', () async {
      late http.Request sent;
      final client = ApiClientHttp(
        baseUrl: 'https://api.test',
        client: MockClient((request) async {
          sent = request;
          return _json(<String, Object?>{'id': 7});
        }),
      );
      addTearDown(client.close);

      final response = await client.post('/items', body: const <String, Object?>{'a': 1});

      expect(sent.method, 'POST');
      expect(sent.headers['Content-Type'], 'application/json; charset=UTF-8');
      expect(sent.body, '{"a":1}');
      expect(response.statusCode, 200);
      expect(response.body, <String, Object?>{'id': 7});
    });

    test('decodes a body over 1000 bytes', () async {
      final items = <String>[for (var i = 0; i < 50; i++) 'item number $i'];
      final unpadded = jsonEncode(<String, Object?>{'items': items, 'padding': ''}).length;
      final source = <String, Object?>{'items': items, 'padding': 'x' * (2000 - unpadded)};
      final client = ApiClientHttp(
        baseUrl: 'https://api.test',
        client: MockClient((request) async => _json(source)),
      );
      addTearDown(client.close);

      final response = await client.get('/items');

      expect(response.contentLength, 2000);
      expect(response.body, source);
    });

    test('401 and 403 are authorization failures', () async {
      for (final status in const <int>[401, 403]) {
        final client = ApiClientHttp(
          baseUrl: 'https://api.test',
          client: MockClient((request) async => _json(<String, Object?>{}, status: status)),
        );
        addTearDown(client.close);

        await expectLater(
          client.get('/me'),
          throwsA(
            isA<APIClientException$Authorization>().having(
              (error) => error.statusCode,
              'statusCode',
              status,
            ),
          ),
        );
      }
    });

    test('404 with a JSON body is a client failure that keeps the body', () async {
      final client = ApiClientHttp(
        baseUrl: 'https://api.test',
        client: MockClient(
          (request) async => _json(<String, Object?>{'code': 'not_found'}, status: 404),
        ),
      );
      addTearDown(client.close);

      await expectLater(
        client.get('/items/1'),
        throwsA(
          isA<APIClientException$Client>()
              .having((error) => error.statusCode, 'statusCode', 404)
              .having((error) => error.data, 'data', <String, Object?>{'code': 'not_found'}),
        ),
      );
    });

    test('500 is a network failure', () async {
      final client = ApiClientHttp(
        baseUrl: 'https://api.test',
        client: MockClient((request) async => _json(<String, Object?>{}, status: 500)),
      );
      addTearDown(client.close);

      await expectLater(
        client.get('/items'),
        throwsA(
          isA<APIClientException$Network>().having((error) => error.statusCode, 'statusCode', 500),
        ),
      );
    });

    test('a socket error is a network failure', () async {
      final client = ApiClientHttp(
        baseUrl: 'https://api.test',
        client: MockClient((request) async => throw http.ClientException('No route to host')),
      );
      addTearDown(client.close);

      await expectLater(
        client.get('/items'),
        throwsA(
          isA<APIClientException$Network>()
              .having((error) => error.code, 'code', 'network_error')
              .having((error) => error.error, 'error', isA<http.ClientException>()),
        ),
      );
    });

    test('middlewares run in order and see the mapped exception', () async {
      final log = <String>[];
      Object? outerError;
      final client = ApiClientHttp(
        baseUrl: 'https://api.test',
        client: MockClient((request) async => _json(<String, Object?>{}, status: 401)),
        middlewares: <ApiClientMiddleware>[
          ApiClientMiddlewareWrapper(
            onRequest: (request, context) async => log.add('a-request'),
            onError: (error, stackTrace, context) async => outerError = error,
          ).call,
          ApiClientMiddlewareWrapper(onRequest: (request, context) async => log.add('b-request'))
              .call,
        ],
      );
      addTearDown(client.close);

      await expectLater(client.get('/me'), throwsA(isA<APIClientException$Authorization>()));

      expect(log, <String>['a-request', 'b-request']);
      expect(outerError, isA<APIClientException$Authorization>());
    });

    test('a middleware can retry after a 401', () async {
      var calls = 0;
      final client = ApiClientHttp(
        baseUrl: 'https://api.test',
        client: MockClient(
          (request) async => ++calls == 1
              ? _json(<String, Object?>{}, status: 401)
              : _json(<String, Object?>{'ok': true}),
        ),
        middlewares: <ApiClientMiddleware>[
          (innerHandler) => (request, context) async {
            try {
              return await innerHandler(request, context);
            } on APIClientException$Authorization {
              return innerHandler(_copy(request), context);
            }
          },
        ],
      );
      addTearDown(client.close);

      final response = await client.get('/me');

      expect(calls, 2);
      expect(response.body, <String, Object?>{'ok': true});
    });
  });
}
