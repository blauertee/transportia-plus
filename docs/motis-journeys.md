# Journeys that MOTIS accepts

Every itinerary view has a working share link, which other MOTIS apps open
through `/refresh-itinerary`. So every journey the app shows or keeps as one
trip has to be one MOTIS accepts as an itinerary: a search result, a saved
trip, a plan, and any journey stitched, caught or joined in the app.

## What MOTIS refuses or misreads

- **Two street legs in a row** are refused (`invalid leg structure`).
- **Two rides back to back** are read as staying seated.

The app therefore asks the planner for a journey as a whole
(`plannerItineraryId`, `JourneyGraphService.planWhole`). That joins stopovers at
the stations and puts a walk between two rides. A journey without an id gets one
when it is shared (`shareableId`).

## Joined at a change

A journey joined at a change is shown or kept only as the planner planned it
whole (`takePlanned`), so that every change has its walk worked out and drawn.
When the planner can't, the journey is left out and the rider is told. It is
never kept without its walk.

MOTIS does not check that a change can be made: it walks the rider across after
the train has gone. `everyChangeFits` checks it, by planned or live times.

## The way to the first ride and from the last

MOTIS takes each as one leg in its mode (`RENTAL`, `CAR_PARKING`), however many
legs it answers with. It looks for any vehicle within the limit, and times out
on a wide one. So ask with the journey's own time and rental provider
(`toRefreshParams(itinerary:)`), and keep the journey's own legs there.

A car times out the same way; feet and the rider's own bike are found quickly.
A shared link has only the opaque id. That is base64 of MOTIS's
`itinerary_id.proto`: each leg's times, places and mode, but not the rental
provider. `ItineraryId.tryDecode` reads it, so a rental or a car on a link is
looked for within its own time too (`toRefreshParams(linkId:)`).
