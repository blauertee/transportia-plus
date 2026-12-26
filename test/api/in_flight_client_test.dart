import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:transportia/api/in_flight_client.dart';

void main() {
  test('a request counts until its answer is all there', () async {
    final body = StreamController<List<int>>();
    final client = InFlightClient(
      MockClient.streaming(
        (_, _) async => http.StreamedResponse(body.stream, 200),
      ),
    );
    final answer = client.get(Uri.https('example.org', '/'));
    await pumpEventQueue();
    expect(InFlightClient.count, 1);

    body.add([104, 105]);
    await pumpEventQueue();
    expect(InFlightClient.count, 1);

    await body.close();
    expect((await answer).body, 'hi');
    expect(InFlightClient.count, 0);
  });

  test('a request that fails is not under way any more', () async {
    final client = InFlightClient(
      MockClient((_) async => throw http.ClientException('offline')),
    );
    await expectLater(
      client.get(Uri.https('example.org', '/')),
      throwsA(isA<http.ClientException>()),
    );
    expect(InFlightClient.count, 0);
  });
}
