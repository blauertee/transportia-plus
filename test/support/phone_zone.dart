import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/place_clock.dart';

/// Runs the tests of the group it is called in on a phone set to [tz], whatever
/// machine they run on.
///
/// Give them their times in UTC: `DateTime(...)` is the machine's own time,
/// which the phone no longer goes by.
void usePhoneZone(String tz) {
  setUp(() => debugPhoneZone = tz);
  tearDown(() => debugPhoneZone = null);
}

/// [usePhoneZone] for a whole file, called first in its `main`: what groups
/// work out before their tests run is by that phone too.
void usePhoneZoneHere(String tz) {
  debugPhoneZone = tz;
  setUp(() => debugPhoneZone = tz);
}
