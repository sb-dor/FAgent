// The HTTP client of the app on `package:http`: an `http.Client` sends the requests. The base
// class does the rest (the URL, the middlewares, the status codes and the decoding).
import 'package:api_client/src/api_client_base.dart';
import 'package:http/http.dart' as http;

/// {@template api_client_http}
/// An [ApiClientBase] that sends through an [http.Client]: the one given, or a new one.
/// {@endtemplate}
final class ApiClientHttp extends ApiClientBase {
  /// {@macro api_client_http}
  ApiClientHttp({required super.baseUrl, http.Client? client, super.middlewares})
    : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => _client.send(request);

  @override
  void close() => _client.close();
}
