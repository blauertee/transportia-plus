# Transitous API fixtures

Real responses captured from `api.transitous.org` (MOTIS `v2.11.1`) on
2026-08-08. They exist so model parsing is tested against what the server
actually sends — exponential numbers, absent optional fields and all — rather
than against hand-written JSON that agrees with our assumptions.

| file | request |
|---|---|
| `plan.json` | `/api/v6/plan` Berlin→Hamburg, `withFares`, `detailedTransfers`, `detailedLegs`, `numLegAlternatives=2` |
| `trip.json` | `/api/v6/trip` for a trip taken from `plan.json` |
| `stoptimes.json` | `/api/v6/stoptimes` at Alexanderplatz, `withAlerts`, `fetchStops` |
| `stop.json` | `/api/v6/stop` for Alexanderplatz |
| `geocode.json` | `/api/v1/geocode?text=Alexanderplatz` |
| `reverse_geocode.json` | `/api/v1/reverse-geocode` near Alexanderplatz |
| `geocode_rewe.json` | `/api/v1/geocode?text=Rewe&place=52.52,13.405&placeBias=1.5&numResults=20` (2026-09-28) |
| `geocode_kadewe.json` | `/api/v1/geocode?text=KaDeWe&numResults=5` (2026-12-22), with place ids without brackets |
| `geocode_springfield.json` | `/api/v1/geocode?text=Springfield&place=52.52,13.405&placeBias=1.5&numResults=20` (2026-09-28) |
| `geocode_paris.json` | `/api/v1/geocode?text=Paris&place=52.52,13.405&placeBias=1.5&numResults=20` (2026-09-28) |
| `map_initial.json` | `/api/v1/map/initial` — carries `serverConfig` |
| `map_stops.json` | `/api/v1/map/stops` over central Berlin |
| `map_routes.json` | `/api/experimental/map/routes` over central Berlin |
| `one_to_all.json` | `/api/v6/one-to-all` from Alexanderplatz, 15 min |
| `one_to_many.json` | `/api/v1/one-to-many`, walking, `withDistance` |
| `one_to_many_intermodal.json` | `/api/experimental/one-to-many-intermodal` |
| `rentals.json` | `/api/v1/rentals` over central Berlin, all sub-resources |
| `rentals_groups.json` | `/api/v1/rentals?withProviders=false` — every provider group, nothing else (2026-09-29) |
| `health.json` | `/api/v1/health` |
| `debug_transfers.json` | `/api/debug/transfers` for Alexanderplatz |
| `refresh_itinerary_bike.json` | `/api/v6/refresh-itinerary` for the #35 journey (bike → S3 → bike, Berlin), `preTransitModes=BIKE&postTransitModes=BIKE`, `maxPre/PostTransitTime=3600`, full geometry (2026-10-04, `v2.11.3`) |
| `plan_itinerary_rental.json` | one itinerary from `/api/v6/plan` Kottbusser Tor area → Alexanderplatz, `preTransitModes=RENTAL&preTransitRentalFormFactors=SCOOTER_STANDING`: walk, Dott scooter, walk, U5, walk (2026-10-04, `v2.11.3`) |
| `refresh_itinerary_bike_placeholders.json` | the same refresh as `refresh_itinerary_bike.json` with no limits sent (server default 900 s): both bike legs come back as cancelled placeholders with a `no offset found` alert |
| `refresh_itinerary_rental.json` | `/api/v6/refresh-itinerary` for `plan_itinerary_rental.json`, `preTransitRentalFormFactors=SCOOTER_STANDING&preTransitRentalProviders=de-DottBerlin`, `maxPre/PostTransitTime=1500`, `detailedTransfers=false` |
| `refresh_itinerary_rental_swapped.json` | the same without the rental filters: the server picks a Call a Bike bicycle elsewhere |
| `refresh_itinerary_rental_none.json` | the same with the filters and `maxPre/PostTransitTime=60`: a single cancelled `RENTAL` placeholder for the first mile, and the last walk as a placeholder too |
| `plan_journey_graph.json` | `/api/v5/plan` Wildau → Lindau Insel, 27 Oct 2026 10:40, the first three of eight itineraries: two that share ICE 1507, one over ICE 1009 to Ingolstadt (2026-10-27) |
| `plan_journey_graph_onward.json` | `/api/v5/plan` from Ingolstadt Hbf by stop id at 15:58 the same day, to Lindau Insel: the search on from ICE 1009, first two itineraries |
| `plan_same_departure.json` | `/api/v6/plan` from London Kings Cross by stop id, 28 Oct 2026 15:05, to central Prague, the first three of five itineraries: two leave together on EST 9040, and the one over Paris Est shares its TGV onward with the earlier EST 9036 (2026-10-27) |
| `plan_london_paris.json` | `/api/v6/plan` London St Pancras International → Paris Gare du Nord, both by stop id, 29 Dec 2026 11:00 UTC, `detailedTransfers`, the first three of six itineraries: one Eurostar each, leaving in `Europe/London` and getting in in `Europe/Paris` (2026-12-28) |
| `plan_new_york_chicago.json` | `/api/v6/plan` New York Penn Station → Chicago Union Station by stop id, 29 Dec 2026 19:00 UTC, `detailedLegs=false&detailedTransfers=false`, the first three of four itineraries, all through the night from `America/New_York` to `America/Chicago`; the third is one train (2026-12-28) |
| `plan_tokyo_midnight.json` | the same from Tokyo Station (35.6812,139.7671) → Shinjuku, 29 Dec 2026 14:50 UTC: the last itinerary before midnight in Tokyo and the first after it (2026-12-28) |
| `plan_los_angeles.json` | the same from Hollywood / Vine → Los Angeles Union Station (34.0560,-118.2347), 29 Dec 2026 17:00 UTC, the first itinerary (2026-12-28) |
| `plan_mumbai.json` | the same from Chhatrapati Shivaji Maharaj Terminus (18.9400,72.8353) → Dadar (19.0194,72.8432), 29 Dec 2026 04:00 UTC, the first itinerary (2026-12-28) |
| `geocode_new_york.json` | `/api/v1/geocode?text=New York Penn Station&numResults=3`: no `tz` on any of them (2026-12-28) |
| `stoptimes_new_york.json` | `/api/v6/stoptimes?stopId=us-Amtrak_NYP&n=1`: the stop time's place has a `tz`, the response's own `place` has none (2026-12-28) |
| `stoptimes_none.json` | `/api/v6/stoptimes?center=44.428,-110.588&radius=300&n=1`, where nothing calls (2026-12-28) |
| `plan_split_ride.json` | four itineraries from `/api/v5/plan` Köln Hbf → Amsterdam Centraal, 28 Oct 2026 17:00, `detailedTransfers=false`, from the first pages merged: all four on one coach to Rotterdam; two go on by Intercity to Amsterdam Centraal and two change at Leiden, and by departure the two that change sit between the other two (2026-10-27) |
| `plan_shared_after_first_mile.json` | `/api/v6/plan` Pankow (52.573,13.412) → Potsdam Hbf, 9 Nov 2026 10:00: one result walks to S+U Pankow and another takes tram 50 there, both for the same S2, S42 and S7, with a result over U2 leaving between them (2026-11-08) |
| `plan_one_train.json` | `/api/v5/plan` Alexanderplatz (52.5219,13.4132) → München Hbf (48.1402,11.5600), arriving by 21 Dec 2026 14:40, two of six itineraries: ICE 371 boarded at Berlin Hbf in one and at Südkreuz in the other, the same trip (2026-12-20) |
| `plan_trip_plans.json` | `/api/v6/plan` Alexanderplatz (52.5219,13.4132) → Augustusplatz, Leipzig (51.3397,12.3810), 5 Dec 2026 09:00, `detailedTransfers`, `detailedLegs`: three of six itineraries, S5 with a 3 min change to ICE 597 at Berlin Hbf; U5 to ICE 91 half an hour later; S3, ICE 373 from Berlin Hbf and IC 2235 via Halle (2026-12-03) |
| `refresh_itinerary_renumbered.json` | `/api/v6/refresh-itinerary` for the first itinerary of `plan_trip_plans.json`, by its opaque id, after DELFI had renumbered its trips: ICE 597 and tram 4 come back under new trip ids, the S5 as a cancelled stand-in without one (2026-12-20) |
| `refresh_itinerary_ride.json` | `/api/v6/refresh-itinerary` POST with ICE 597 from `plan_trip_plans.json` alone as the structured id, its old trip id and all: the ride under its new id (2026-12-20) |
| `trip_not_found.json` | `/api/v6/trip` for ICE 597's old trip id: 404, `trip not found` (2026-12-20) |
| `plan_two_timetables.json` | `/api/v6/plan` Alexanderplatz (52.5219,13.4132) → Augustusplatz, Leipzig (51.3397,12.3810), 4 Jan 2027 08:00 UTC, `detailedTransfers`, `useRoutedTransfers`, `detailedLegs=false`, two of the itineraries of one answer: ICE 91 after the same S3, once as the German timetable has it and once as the Austrian (2026-12-30) |
| `plan_two_timetables_apart.json` | the same from Potsdamer Platz (52.5096,13.3760), one itinerary each of two answers (the first asked for `HIGHSPEED_RAIL,BUS,TRAM` alone): by bus to the German ICE 91 at Berlin Hbf, by FEX to the Austrian at Südkreuz (2026-12-30) |
| `trips_two_timetables.json` | thirteen `/api/v6/trip` answers with `detailedLegs=false`, by name: RJX 66 under its four ids while it was late, two of them live, and RJX 866 coupled to it; the halves of Munich's S1 and of Aachen's RB20; RE1 52792 cancelled under one id and running under another; ICE 107 cancelled from Bochum on in the German timetable and not in the Swiss (2026-12-30) |

## Trimming

Thirteen files were shortened after capture, because the endpoints return far
more than a parser test needs: `map_routes.json` keeps 1 route, 3 polylines
and 5 stops; `one_to_all.json` keeps 30 reachable places; `map_stops.json`
keeps 20 stops; `debug_transfers.json` keeps 5 equivalences and 15
transfers; the two `plan_journey_graph` files and
`plan_same_departure.json`, `plan_one_train.json`, `plan_london_paris.json`, `plan_new_york_chicago.json`, `plan_tokyo_midnight.json`, `plan_los_angeles.json`, `plan_mumbai.json`, `plan_two_timetables.json` and `plan_two_timetables_apart.json` keep the itineraries named above, and `plan_split_ride.json` keeps only its four itineraries, without the page cursors. Nothing else was edited, and no field was removed — array
lengths are the only thing that differs from the wire.

Because of that, do not assert cross-references in `map_routes.json`: its
route no longer indexes the polylines and stops that remain.

## Coordinate formats

The captures record a real inconsistency worth remembering. `/one-to-many`
and `/one-to-many-intermodal` take `lat;lon` and reject `lat,lon`; every other
endpoint takes `lat,lon`. `/rentals` accepts `lat;lon` without complaint and
answers with providers from the wrong region, so getting it backwards there
produces bad data instead of an error.

## Refreshing

Re-capture with the requests above when the API changes. Keep them compact
(`json.dump(..., separators=(',', ':'))`) — they are parser inputs, not
documents meant to be read as diffs.
