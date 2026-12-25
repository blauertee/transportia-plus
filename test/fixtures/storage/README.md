# Stored data for test links

What the app keeps, as `transportia-test://storage/replace` reads it: see
`docs/test-links.md`.

| file | holds |
|---|---|
| `fresh.json` | A new install past the welcome screens |
| `trip_with_plans.json` | One saved trip of three plans, Alexanderplatz → Augustusplatz, Leipzig, on 5 Dec 2026: the itineraries of `../transitous/plan_trip_plans.json` |

Only public places go in here, never a dump of someone's app.

Each carries the storage version that wrote it, so a later build migrates it
as it would an install of that version. Leave that as it is when storage
changes; `test/test_links/test_storage_test.dart` checks that they still
load.

The times are of the day the journeys were captured. For a trip still ahead,
move every time in the file by the same amount before loading it. The server
no longer knows these runs, so looking them up fails, as it does for a trip
saved long ago.
