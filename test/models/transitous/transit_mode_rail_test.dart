import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/transitous/enums.dart';

void main() {
  test('regional trains and up are mainline, the deprecated alias too', () {
    for (final mode in [
      TransitMode.rail,
      TransitMode.highspeedRail,
      TransitMode.longDistance,
      TransitMode.nightRail,
      TransitMode.regionalRail,
      TransitMode.regionalFastRail,
    ]) {
      expect(mode.isRegionalOrLongerRail, isTrue, reason: mode.name);
      expect(mode.isTrain, isTrue, reason: mode.name);
    }
  });

  test('a suburban train is a train, but not mainline', () {
    expect(TransitMode.suburban.isTrain, isTrue);
    expect(TransitMode.suburban.isRegionalOrLongerRail, isFalse);
  });
}
