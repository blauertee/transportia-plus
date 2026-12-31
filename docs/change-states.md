# Change states: at risk and likely missed

`Changeover.state` (`lib/utils/changeover.dart`) gives every change one
verdict from live times, shared by its row and the notices:

- **Likely missed**: the live gap is shorter than the walk itself, its
  distance at `kChangeWalkMetresPerMinute` (70 m/min, 4.2 km/h), capped at
  the planner's transfer time.
- **At risk**: the gap is shorter than planned and shorter than the
  planner's transfer time plus `kAtRiskSlack` (2 min), or under a minute:
  "0 min to change" never stands without a warning.
- **Fine** otherwise, and always without real-time data.

Once the ride on from a likely missed change has left, the app still cannot
see whether the rider made it (a held train, a fast walk). The notices then
give both live times in the order they happened, "S5 got in at 10:05,
ICE 597 left at 10:04.", rather than "you missed". Where a ride's name is
longer than `kGoneRideNameLength` (8), they say "You most likely missed this
change." (`changeGoneMessage`, `lib/utils/leg_notices.dart`).

## The way to the first train

`SettingOff`, beside `Changeover`, judges the way to the first service. The
app doesn't know whether the rider has set off, so it says nothing before they
should have: until then they can leave sooner. From then on:

- **Likely missed**: there is less time than the walk itself, as above. By bike
  or car: it gets there after the train has left.
- **At risk**: less than the planner's time for it.
- **Fine** otherwise, without real-time data, and where the journey starts with
  the train.

`PlanBreak.of` with a `now` counts it as the first place a plan can break. The
itinerary, the trip's card and the Mesh all ask that, with the same clock and the
same times, also where only another plan knows how that train runs
(`one-train.md`).
Another plan is open then when it boards something else at that stop in time, or
can still be taken from the start (`isOpenPastFirstRide`,
`lib/utils/still_works.dart`).

## When the rider gets there

The gap runs from when the arriving ride itself gets in, by live times
(`Changeover.arrivesAt`), not from the walk's start, which the planner may put
minutes later. The place the walk starts at has that arrival too, but as of when
the walk was planned: a refresh that asks for the rides one by one brings no
walks. So the ride decides, and the place only stands in where no ride is known.

The walk itself is moved with its ride (`withWalksAfterRides`,
`lib/utils/walk_times.dart`) after every refresh, whole or per trip, when a
stored trip is read, and where a plan takes over how another's ride runs. Its
start, its end and the arrival at its first place then agree with the ride, and
the last walk moves the arrival at the end of the journey.

## Why not the planner's transfer time for "missed"

The planner pads short walks heavily. On a tight change the padded time is
the whole planned gap, so judging "missed" by it turns every minute of delay
into a miss, and "at risk" can never show on the changes it is for. Berlin
Hbf, Track 16 to Track 4: 56 m, planned as 3 min, in a 3 min change. One
minute late leaves 2 min for a walk of under one.

## Measured

Every change (a walk between two rides) in the captures in
`test/fixtures/transitous/`, de-duplicated:

| Station | Distance | Transfer time | Walk at 70 m/min | Padding |
|---|---:|---:|---:|---:|
| S+U Berlin Hauptbahnhof | 54 m | 180 s | 46 s | 134 s |
| S+U Berlin Hauptbahnhof | 56 m | 180 s | 48 s | 132 s |
| S+U Berlin Hauptbahnhof | 216 m | 240 s | 185 s | 55 s |
| Bergedorf | 68 m | 120 s | 58 s | 62 s |
| S Hackescher Markt | 125 m | 120 s | 107 s | 13 s |
| S Südkreuz | 40 m | 120 s | 34 s | 86 s |
| S Südkreuz | 101 m | 120 s | 87 s | 33 s |
| Wasserburg Bahnhof | 56 m | 300 s | 48 s | 252 s |
| Ulm Hauptbahnhof | 241 m | 300 s | 207 s | 93 s |
| Leipzig Hbf | 295 m | 300 s | 253 s | 47 s |
| Gare de l'Est | 85 m | 120 s | 73 s | 47 s |
| Paris-Nord | 258 m | 240 s | 221 s | 19 s |
| Offenburg | 207 m | 180 s | 177 s | 3 s |
| Freiburg Hauptbahnhof | 334 m | 300 s | 286 s | 14 s |
| München Hbf | 371 m | 120 s | 318 s | −198 s |
| S+U Alexanderplatz | 306 m | 120 s | 262 s | −142 s |
| München Hbf | 1033 m | 660 s | 885 s | −225 s |
| Hamburg Hbf, Ingolstadt Hbf, Halle (Saale) Hbf, Strasbourg | 0 m | 60–300 s | — | — |

What it shows:

- **Short walks are padded by one to two minutes**, up to four (Wasserburg).
  Those are the tight changes this is for.
- **Longer walks are padded little**, and some are planned faster than
  70 m/min (München Hbf, Alexanderplatz). Hence the cap: the walk is never
  taken as longer than the planner's own time.
- **A distance of 0 comes with minutes of transfer time**: the walk was not
  routed, it is not the same platform. It counts as no distance, and the
  transfer time stands in.

## Open

These are timetable captures, not observed changes. Whether riders make a
56 m change in under a minute at a station like Berlin Hbf (stairs, crowds)
is the question to check against real trips before tuning the pace.
