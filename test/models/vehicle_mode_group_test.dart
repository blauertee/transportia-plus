import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/transit_mode_group.dart';
import 'package:transportia/models/transitous/enums.dart';
import 'package:transportia/models/vehicle_mode_group.dart';

/// The group each mode the server can send is switched with.
const _expected = {
  'RAIL': VehicleModeGroup.train,
  'HIGHSPEED_RAIL': VehicleModeGroup.train,
  'LONG_DISTANCE': VehicleModeGroup.train,
  'NIGHT_RAIL': VehicleModeGroup.train,
  'REGIONAL_RAIL': VehicleModeGroup.train,
  'REGIONAL_FAST_RAIL': VehicleModeGroup.train,
  'SUBURBAN': VehicleModeGroup.train,
  'DEBUG_RAILWAY_ROUTE': VehicleModeGroup.train,
  'SUBWAY': VehicleModeGroup.metro,
  'METRO': VehicleModeGroup.metro,
  'TRAM': VehicleModeGroup.tram,
  'BUS': VehicleModeGroup.bus,
  'COACH': VehicleModeGroup.bus,
  'DEBUG_BUS_ROUTE': VehicleModeGroup.bus,
  'FERRY': VehicleModeGroup.ferry,
  'DEBUG_FERRY_ROUTE': VehicleModeGroup.ferry,
  'FUNICULAR': VehicleModeGroup.lift,
  'AERIAL_LIFT': VehicleModeGroup.lift,
  'AREAL_LIFT': VehicleModeGroup.lift,
  'CABLE_CAR': VehicleModeGroup.lift,
  'AIRPLANE': VehicleModeGroup.other,
  'ODM': VehicleModeGroup.other,
  'RIDE_SHARING': VehicleModeGroup.other,
  'FLEX': VehicleModeGroup.other,
  'TRANSIT': VehicleModeGroup.other,
  'OTHER': VehicleModeGroup.other,
  'WALK': VehicleModeGroup.other,
  'BIKE': VehicleModeGroup.other,
  'RENTAL': VehicleModeGroup.other,
  'CAR': VehicleModeGroup.other,
  'HGV': VehicleModeGroup.other,
  'CAR_PARKING': VehicleModeGroup.other,
  'CAR_DROPOFF': VehicleModeGroup.other,
};

void main() {
  test('the expectations cover every mode', () {
    expect(_expected.keys.toSet(), {
      for (final mode in TransitMode.values) mode.wireName,
    });
  });

  for (final MapEntry(key: wireName, value: group) in _expected.entries) {
    test('$wireName is switched with ${group.name}', () {
      expect(VehicleModeGroup.fromWire(wireName), group);
    });
  }

  test('an upstream alias is switched with the mode it stands for', () {
    for (final mode in TransitMode.values) {
      expect(
        VehicleModeGroup.of(mode),
        VehicleModeGroup.of(TransitModeGroup.canonical(mode)),
        reason: mode.wireName,
      );
    }
  });

  test('a missing or unknown mode is switched with other', () {
    for (final wireName in [null, '', 'HOVERCRAFT', 'MONORAIL']) {
      expect(
        VehicleModeGroup.fromWire(wireName),
        VehicleModeGroup.other,
        reason: '$wireName',
      );
    }
  });
}
