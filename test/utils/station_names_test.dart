import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/station_names.dart';

void main() {
  test('drops the line prefix, brackets and a trailing Bhf', () {
    expect(shortStationName('S Südkreuz Bhf (Berlin)'), 'Südkreuz');
    expect(shortStationName('S+U Berlin Hauptbahnhof'), 'Berlin Hbf');
  });

  test('a City, Stop name keeps the stop', () {
    expect(shortStationName('Berlin, Alexanderplatz'), 'Alexanderplatz');
  });

  test('a stop that is only the station keeps its city', () {
    expect(shortStationName('Leipzig, Hauptbahnhof (Tram/Bus)'), 'Leipzig Hbf');
    expect(shortStationName('Halle, Bf'), 'Halle Bf');
  });

  test('a name with nothing to shorten is kept', () {
    expect(shortStationName('Augustusplatz'), 'Augustusplatz');
    expect(shortStationName(''), '');
  });
}
