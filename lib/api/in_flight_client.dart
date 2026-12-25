import 'dart:async';

import 'package:http/http.dart' as http;

/// Counts the requests under way, so a test knows when the app is still
/// waiting for a server. Only debug builds use it.
class InFlightClient extends http.BaseClient {
  InFlightClient([http.Client? inner]) : _inner = inner ?? http.Client();

  final http.Client _inner;

  /// Requests sent whose answer has not arrived in full.
  static int count = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    count++;
    final http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } catch (_) {
      count--;
      rethrow;
    }
    return http.StreamedResponse(
      _untilDone(response.stream),
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  /// [body], counted as under way until it ended or nobody wants the rest.
  static Stream<List<int>> _untilDone(Stream<List<int>> body) async* {
    try {
      yield* body;
    } finally {
      count--;
    }
  }

  @override
  void close() => _inner.close();
}
