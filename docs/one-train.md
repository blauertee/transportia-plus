# One train under several trip ids

Transitous reads many timetables. A train that is in two of them has a trip id
in each, and which one a journey gets is chance: one search from Berlin Hbf to
Leipzig answers with ICE 91 once from the Austrian and twice from the German
timetable. `lib/utils/one_train.dart` decides that they are one.

## The rule

Two rides with different trip ids are on one train when

1. both are trains (not a bus, tram or metro) with the same train number, the
   one number in `tripShortName`: `ICE 91`, `000091`, `406 Chopin`;
2. they call at two or more stations at the same planned minute;
3. they don't part: never do both go on after the last of those calls, or come
   from before the first, and are nowhere together there. Within 5 minutes
   (`_kTimetablesApart`) they are together at a station.

`withOneIdPerTrain` applies it to all journeys that are looked at together, so
that it is one train for all of them or for none: where A is B and B is C, A is
C too. If two of those put together part, all of them stay apart.

## What it was tried on

21 departure boards of 31 December 2026 and 4 January 2027, with every stop of
every trip: Linz, Salzburg, Bregenz, Wien, Basel, Zürich, München, Aachen, Köln,
Hamm, Berlin, Leipzig, Praha, Bruxelles, Paris (Lyon and Montparnasse), London,
København, Milano and New York.

- 324 pairs of trips with one number met at some minute. 288 are taken for one
  train, and by their names, numbers and stops each of them is. The other 36 stay
  two. Most look like single trains as well: their timetables end at different
  border points or halls of a station, or differ by a minute at all but one stop.
  Any allowance from 1 to 5 minutes for the third point gives these figures.
- 52 pairs have one name, at least two stops at the same minute, and different
  numbers. Most are halves of a train that run coupled: Munich's S1 to the
  airport and to Freising, Aachen's RB20, the RB33. So the name can't decide.
- 161 more pairs run together under different names and numbers: RJX 64 to Munich
  and RJX 864 to Bregenz, the ICE that are split at Hamm.
- No timetable had one number for two trains, or a line's number in place of a
  train's.

## Names and stops

The copies have names of their own ("RJX 66", "xpress 66", "90"), other modes
(`HIGHSPEED_RAIL`, `LONG_DISTANCE`), agencies, headsigns, stop ids and stop
names. 87 of 530 pairs of names for one stop are two by `isOneStation` ("Berlin
Südkreuz" and "S Südkreuz Bhf (Berlin)"). On one train the stop is told by where
it calls: `getOnTogether`, `getOffTogether`.

## Live times

Of 255 such pairs on six boards of 30 December, while they were under way,

- 103 had live times under one id and none under the other, which then says the
  train is on time: RJX 66 was 13 minutes late into Linz by two of its four ids.
  So the times of the one are used for the other (`withTimesOfCopies`).
- 12 had live times under both, never more than 2 minutes apart. Each keeps its
  own.
- 3 were cancelled under one id only. RE1 52792 was cancelled under one and
  planned to run under the other; ICE 107 was cancelled from Bochum on, while the
  Swiss timetable still had it from Basel. Those stay two trains, each as its own
  timetable has it.

Times are only taken from a check about as new as the plan's own. A train that
was 11 minutes late an hour ago may have caught up, and a rider told so as news
misses it. Saved trips checks the plans of a trip every minute, one after the
other, so two checks up to 2 minutes apart (`kSameRound`) are of one round, and of
those the latest counts. Anything older is left at the timetable's time. The
itinerary checks one plan alone, so it has the plan with the copy checked too, if
that wasn't just done (`plansToAsk`).

This also covers a copy that is cancelled since: such a check isn't stored
(`SavedTripsService.shouldStoreLiveResult`), so the plan keeps its last delay, but
under its old check time.

## What it can't tell

- Halves under one number, as long as both journeys get off before they part.
- One train that one journey leaves where the other boards it, with no third
  journey that rides through.
- Trains without a number in their timetable (Skåne, New Jersey), and buses,
  trams and metros that two timetables have.
