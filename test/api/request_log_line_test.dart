import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:transportia/api/request_log_line.dart';
import 'package:transportia/api/transitous_api_exception.dart';

void main() {
  group('loggableQuery', () {
    test('shows how the app searched, names where without saying it', () {
      final line = loggableQuery(const {
        'fromPlace': '52.521918,13.413215',
        'toPlace': 'de-DELFI_de:11000:900003201',
        'arriveBy': 'true',
        'transitModes': 'TRANSIT',
        'text': 'Alexanderplatz',
        'time': '2026-12-06T10:00:00Z',
      });

      expect(
        line,
        'fromPlace toPlace arriveBy=true transitModes=TRANSIT text time',
      );
      expect(line, isNot(contains('52.5')));
      expect(line, isNot(contains('Alexanderplatz')));
      expect(line, isNot(contains('DELFI')));
    });

    test('leaves unset parameters out', () {
      expect(loggableQuery(const {'n': '25', 'pageCursor': null}), 'n=25');
    });

    test('is empty for no parameters', () {
      expect(loggableQuery(const {}), isEmpty);
    });

    test('cuts a long value', () {
      final line = loggableQuery({'providers': 'x' * 100});
      expect(line, 'providers=${'x' * 60}…');
    });
  });

  group('loggableTransportError', () {
    test('drops the URL package:http puts into a ClientException', () {
      final error = http.ClientException(
        'Connection reset',
        Uri.parse('https://example.org/api/v6/plan?fromPlace=52.52,13.41'),
      );
      final line = loggableTransportError(error);
      expect(line, 'ClientException: Connection reset');
      expect(error.toString(), contains('52.52'), reason: 'why it is needed');
    });

    test('keeps any other error as it is', () {
      expect(
        loggableTransportError(const FormatException('bad')),
        'FormatException: bad',
      );
    });
  });

  group('loggableServerMessage', () {
    test('blanks a coordinate pair MOTIS quotes back', () {
      expect(
        loggableServerMessage('no stop near 52.520000,13.405000 found'),
        'no stop near <coordinates> found',
      );
      expect(loggableServerMessage('at -33.86, 151.2'), 'at <coordinates>');
    });

    test('leaves a message without coordinates alone', () {
      const message = 'enum RealtimeModeEnum: unknown value FULL';
      expect(loggableServerMessage(message), message);
    });
  });

  test('a TransitousApiException blanks coordinates in its text', () {
    final error = TransitousApiException('no stop near 52.52,13.405');
    expect(
      error.toString(),
      'TransitousApiException: no stop near <coordinates>',
    );
    expect(error.message, 'no stop near 52.52,13.405', reason: 'kept as is');
  });
}
