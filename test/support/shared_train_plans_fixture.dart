import 'package:transportia/utils/place_clock.dart';
import 'package:transportia/models/itinerary.dart';

import 'evening_plans_fixture.dart';
import 'journey_fixtures.dart';

const _dresden = FixturePlace(
  'Dresden Hbf',
  51.0403,
  13.7319,
  stopId: 'dresden',
);

/// The trip ids of the rides below, to cancel or delay one by.
const s5 = 's5';
const re1 = 're1';
const ice597 = 'ice 597';
const ice91 = 'ice 91';
const re50 = 're50';
const ic2447 = 'ic 2447';

/// [hour]:[minute] on the morning the plans below travel, local time.
DateTime morning(int hour, int minute) =>
    momentOf(DateTime(2030, 6), hour: hour, minute: minute, tz: null);

/// Alexanderplatz 10:20 → Dresden Hbf 13:39: S5 (in at 10:26), ICE 597 from
/// Berlin Hbf 10:36 to Leipzig Hbf 11:51, RE50 at 12:01.
Itinerary sharedTrainPlanA({
  Set<String> cancelled = const {},
  Map<String, Duration> late = const {},
}) => _journey(
  leaves: morning(10, 20),
  way: s5,
  train: ice597,
  on: re50,
  onTakes: const Duration(minutes: 98),
  changeAtLeipzig: const Duration(minutes: 10),
  cancelled: cancelled,
  late: late,
);

/// Alexanderplatz 10:15 → Dresden Hbf 13:26: RE1 (in at 10:21), the same
/// ICE 597, IC 2447 at 12:16.
Itinerary sharedTrainPlanB({
  Set<String> cancelled = const {},
  Map<String, Duration> late = const {},
}) => _journey(
  leaves: morning(10, 15),
  way: re1,
  train: ice597,
  on: ic2447,
  onTakes: const Duration(minutes: 70),
  changeAtHbf: const Duration(minutes: 15),
  changeAtLeipzig: const Duration(minutes: 25),
  cancelled: cancelled,
  late: late,
);

/// Alexanderplatz 10:25 → Dresden Hbf 13:26: RE1 (in at 10:31), an ICE 91 of
/// its own from Berlin Hbf 10:50 to Leipzig Hbf 12:05, the same IC 2447.
Itinerary ownTrainPlan({
  Set<String> cancelled = const {},
  Map<String, Duration> late = const {},
}) => _journey(
  leaves: morning(10, 25),
  way: re1,
  train: ice91,
  on: ic2447,
  onTakes: const Duration(minutes: 70),
  changeAtHbf: const Duration(minutes: 19),
  changeAtLeipzig: const Duration(minutes: 11),
  cancelled: cancelled,
  late: late,
);

/// [way] to Berlin Hbf, [train] to Leipzig Hbf, [on] to Dresden Hbf, with
/// the rides [cancelled] and [late] by their trip ids.
Itinerary _journey({
  required DateTime leaves,
  required String way,
  required String train,
  required String on,
  required Duration onTakes,
  required Duration changeAtLeipzig,
  required Set<String> cancelled,
  required Map<String, Duration> late,
  Duration changeAtHbf = const Duration(minutes: 10),
}) {
  final json = journeyJson(
    departure: leaves,
    rides: [
      FixtureRide(
        alexanderplatz,
        hauptbahnhof,
        tripId: way,
        length: const Duration(minutes: 6),
        changeAfter: changeAtHbf,
      ),
      FixtureRide(
        hauptbahnhof,
        leipzig,
        tripId: train,
        length: const Duration(minutes: 75),
        changeAfter: changeAtLeipzig,
      ),
      FixtureRide(leipzig, _dresden, tripId: on, length: onTakes),
    ],
  );
  for (final leg in (json['legs'] as List).cast<Map<String, dynamic>>()) {
    if (cancelled.contains(leg['tripId'])) {
      leg['cancelled'] = true;
      leg['realTime'] = true;
    }
    if (late[leg['tripId']] case final by?) delayRide(leg, by);
  }
  json['startTime'] = (json['legs'] as List).first['startTime'];
  json['endTime'] = (json['legs'] as List).last['endTime'];
  return Itinerary.fromJson(json);
}
