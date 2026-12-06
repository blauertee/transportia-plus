import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../environment.dart';
import '../models/motis_request_record.dart';
import '../utils/app_log.dart';
import 'motis_request_log.dart';
import 'request_log_line.dart';
import 'transitous_api_exception.dart';
import 'transitous_endpoint.dart';

const String _kLog = 'TransitousClient';

/// Numbers each request in the log, so a response can be paired with its
/// request when several are under way at once.
int _requestCount = 0;

/// Decodes a successful response body into a model.
typedef ResponseParser<T> = T Function(dynamic json);

/// The single place in the app that performs MOTIS HTTP requests.
///
/// Centralising this buys three things the previous per-service `http.get`
/// calls did not have: a request timeout, MOTIS's `{"error": "..."}` body
/// surfaced instead of a bare status code, and an injectable [http.Client] so
/// endpoints can be tested without a network.
class TransitousClient {
  TransitousClient({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 30),
  }) : _http = httpClient ?? http.Client();

  /// Client used by the app. Tests replace this with one wrapping a
  /// `MockClient` and restore it afterwards.
  static TransitousClient instance = TransitousClient();

  final http.Client _http;
  final Duration timeout;

  /// [host] sends this one request somewhere other than the rider's server:
  /// a shared trip has to be read back on the server that planned it.
  Future<T> get<T>(
    TransitousEndpoint endpoint,
    Map<String, String?> query,
    ResponseParser<T> parse, {
    String? host,
  }) {
    final Uri uri;
    try {
      uri = uriFor(endpoint, query, host: host);
    } on FormatException catch (e) {
      return Future.error(_badHost(e));
    }
    final headers = Environment.transitousHeaders();
    return _send(
      endpoint,
      uri,
      parse,
      () => _http.get(uri, headers: headers),
      method: 'GET',
      headers: headers,
      query: query,
      otherHost: host != null,
    );
  }

  /// POST variant, needed where a parameter is too large for a URL.
  ///
  /// `/refresh-itinerary` is the real case: its `itineraryId` runs to roughly
  /// 1.3 KB, which overflows common URL limits once other parameters are added.
  Future<T> post<T>(
    TransitousEndpoint endpoint,
    Map<String, String?> query,
    Object body,
    ResponseParser<T> parse,
  ) {
    final Uri uri;
    try {
      uri = uriFor(endpoint, query);
    } on FormatException catch (e) {
      return Future.error(_badHost(e));
    }
    final headers = {
      ...Environment.transitousHeaders(),
      'content-type': 'application/json',
    };
    final encoded = json.encode(body);
    return _send(
      endpoint,
      uri,
      parse,
      () => _http.post(uri, headers: headers, body: encoded),
      method: 'POST',
      headers: headers,
      body: encoded,
      query: query,
    );
  }

  /// A host that cannot be put in a URL, reported as any other failed
  /// request rather than thrown at whoever asked: callers handle
  /// [TransitousApiException], and a bad host would otherwise escape them.
  static TransitousApiException _badHost(FormatException cause) {
    AppLog.warning(_kLog, 'Not sending: the server is not an address');
    return TransitousApiException('Not a server address', cause: cause);
  }

  /// Builds the request URI, dropping null parameters so an unset option is
  /// absent rather than sent as an empty string.
  Uri uriFor(
    TransitousEndpoint endpoint,
    Map<String, String?> query, {
    String? host,
  }) {
    final params = <String, String>{
      for (final entry in query.entries)
        if (entry.value != null) entry.key: entry.value!,
    };
    return Uri.https(
      host ?? Environment.transitousHost,
      Environment.pathFor(endpoint),
      params.isEmpty ? null : params,
    );
  }

  /// Sends the request, recording it in the [MotisRequestLog] while that
  /// is on: as pending at once, then with what came back.
  ///
  /// Every request also gets a line in [AppLog], numbered so concurrent
  /// ones can be told apart: what was asked at debug
  /// (parameters by [loggableQuery], never the URL, which holds places),
  /// how it went at info, a failure as a warning.
  Future<T> _send<T>(
    TransitousEndpoint endpoint,
    Uri uri,
    ResponseParser<T> parse,
    Future<http.Response> Function() send, {
    required String method,
    required Map<String, String> headers,
    required Map<String, String?> query,
    String? body,
    bool otherHost = false,
  }) async {
    final request = '#${++_requestCount} $method ${endpoint.name}';
    final params = loggableQuery(query);
    AppLog.debug(
      _kLog,
      '$request${params.isEmpty ? '' : ': $params'}'
      '${otherHost ? ' (on the sharing server)' : ''}',
    );
    final pending = MotisRequestRecord(
      endpoint: endpoint,
      method: method,
      uri: uri,
      headers: headers,
      body: body,
      sentAt: DateTime.now(),
    );
    final logged = MotisRequestLog.add(pending);
    final stopwatch = Stopwatch()..start();
    int? statusCode;
    try {
      final result = await _exchange(endpoint, uri, parse, send, (response) {
        statusCode = response.statusCode;
        AppLog.info(
          _kLog,
          '$request -> ${response.statusCode} in '
          '${stopwatch.elapsedMilliseconds} ms, '
          '${response.bodyBytes.length} B',
        );
      });
      if (logged) {
        MotisRequestLog.replace(
          pending,
          pending.finished(duration: stopwatch.elapsed, statusCode: statusCode),
        );
      }
      return result;
    } on TransitousApiException catch (e) {
      AppLog.warning(
        _kLog,
        '$request failed after ${stopwatch.elapsedMilliseconds} ms'
        '${e.statusCode == null ? '' : ' (HTTP ${e.statusCode})'}: '
        '${loggableServerMessage(e.message)}',
        error: e.cause == null ? null : loggableTransportError(e.cause!),
      );
      if (logged) {
        MotisRequestLog.replace(
          pending,
          pending.finished(
            duration: stopwatch.elapsed,
            statusCode: e.statusCode,
            error: e.message,
          ),
        );
      }
      rethrow;
    }
  }

  Future<T> _exchange<T>(
    TransitousEndpoint endpoint,
    Uri uri,
    ResponseParser<T> parse,
    Future<http.Response> Function() send,
    void Function(http.Response response) onResponse,
  ) async {
    final http.Response response;
    try {
      response = await send().timeout(
        timeout,
        onTimeout: () => throw TransitousTimeoutException(timeout),
      );
    } on TransitousTimeoutException catch (e) {
      throw TransitousApiException(
        'Request timed out after ${timeout.inSeconds}s',
        uri: uri,
        cause: e,
      );
    } catch (e) {
      // Logged once the exception reaches [_send], with the time it took.
      throw TransitousApiException(
        'Could not reach ${uri.authority}',
        uri: uri,
        cause: e,
      );
    }

    onResponse(response);
    if (response.statusCode != 200) {
      final message = _errorMessage(response);
      throw TransitousApiException(
        message,
        statusCode: response.statusCode,
        uri: uri,
      );
    }

    final dynamic decoded;
    try {
      decoded = json.decode(response.body);
    } catch (e) {
      throw TransitousApiException(
        'Response was not valid JSON',
        statusCode: response.statusCode,
        uri: uri,
        cause: e,
      );
    }

    try {
      return parse(decoded);
    } catch (e, stackTrace) {
      AppLog.error(
        _kLog,
        'Could not parse ${endpoint.name} response',
        error: e,
        stackTrace: stackTrace,
      );
      throw TransitousApiException(
        'Unexpected payload from API',
        statusCode: response.statusCode,
        uri: uri,
        cause: e,
      );
    }
  }

  /// MOTIS reports failures as `{"error": "..."}`; those messages name the
  /// actual problem, so prefer them over the status code.
  String _errorMessage(http.Response response) {
    try {
      final decoded = json.decode(response.body);
      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];
        if (error is String && error.isNotEmpty) return error;
      }
    } catch (_) {
      // Left unlogged: a body that is not MOTIS's JSON (a proxy's HTML
      // page) is expected here, and the status code below says enough.
    }
    return 'Unexpected status ${response.statusCode}';
  }

  void close() => _http.close();
}
