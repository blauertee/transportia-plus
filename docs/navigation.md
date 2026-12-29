# Navigation

How the app moves between screens, and where back takes the rider. Add a new
path here in the same commit that adds it.

## Screens are functions

What a screen needs goes in through its constructor; at most one typed answer
comes out; null means the rider went back without one.

```dart
class LocationSearchScreen … with Screen<TransitousLocationSuggestion>
class TimeSelectionOverlay … with Sheet<TimeSelection>
class AddToTripDialog … with Dialog<AddToTripChoice>
class ItineraryDetailScreen … with Screen<Never>   // nothing to answer

final place = await context.open(LocationSearchScreen(…));
widget.answer(context, place);                     // inside: ends it
```

| State | How it is passed |
|---|---|
| What a screen needs | its constructor; a search as one `RoutingParams` |
| What it was opened to find out | `context.open` → its answer |
| One thing after another | `first.followedBy((answer) => next)`, opened like one screen |
| What the rider is doing across several screens | a `Task`: `context.start`, read with `context.task` |
| Going to another tab | `context.goToTab(PlanJourney / ShowTimetable / OpenSettings)` |
| Stored data | the services and their listenables |

**Chains.** Each step opens on top of the one before, so back goes one step
at a time with everything as it was left. The last answer closes them all.
`followedBy` is where an answer is kept even if the rider goes back later.

**In another's place.** `widget.replaceWith(context, next)` puts a screen in
the place of this one. Whoever waits for this one's answer gets the next
one's.

**Live editors.** Travel through hands over each change as it is made
(`onChanged`), and back keeps them. It is the one screen that does.

## Tasks

An answer goes to the screen that opened the one answering. What comes of a
*task* goes to the screen that started it: `task.finish(context, result)`
closes everything opened since. A task belongs to the screens it runs through:
each one opened from them is part of it without being told, and going back
past the first drops it.

`TripTask` (`lib/providers/trip_task.dart`) says what saving a trip means; the
save button leaves it to `saveTrip` (`lib/widgets/save_trip_flow.dart`).

| Task | Started from | A save |
|---|---|---|
| `PlanTrip` | a search on the routing tab, a geo link | a trip of its own, or asks where it goes together with a saved one |
| `AddPlan` | Backup from here, a trip's Mesh, searching a trip again | another plan of that trip |
| `ExtendTrip` | Plan to get further / here, on an itinerary | joins on to that trip, asking nothing; finishes with the plan as it now is, which the itinerary then shows. For a journey that is only a part of a plan going on past it, a trip of its own |

Screens outside of any task, such as a saved trip's detail, save as
`PlanTrip` does.

## Two kinds of back

- **Leaving a screen** slides it back out the way it came. Every screen,
  sheet and dialog is opened with `context.open`
  (`lib/navigation/routes.dart`), so this is the same everywhere.
- **A step** undoes something on the screen you are on — a picked stop, a
  card over the map, a tab other than routing — and is instant. Steps are
  declared with `BackStep` (`lib/navigation/back_step.dart`); one press undoes
  the innermost step that is showing.

The on-screen back button (`context.goBack`) and the system back take the
same path.
`test/navigation_guard_test.dart` fails on any other way of doing either.

## The tree

Each screen goes back to the one it hangs from. Sheets stay open under a
screen opened from them, so back returns to the sheet. Exceptions are marked.

- **Routing** (tab; back: steps below, then leaves the app)
  - Steps, innermost first: focused vehicle → quick settings → stop card →
    place card (a shop or the like the map labels, or a favourite, tapped) →
    long-press pin → search card raised to the top is lowered to where it
    rests → search card lowered over the map is raised again
  - Origin / destination search
    - Map place picker
    - Destination search, after an origin picked with no destination yet —
      back returns to the origin search; the origin picked stays in its field
  - Travel through (hands over each change as it is made)
  - Location settings (when location is blocked)
  - Itinerary list (tabs List and Mesh; opens on the default view set in
    Appearance, its tab first). Only a search's results have the tabs:
    opened for a trip it is the Mesh alone — Trip Mesh View, Backup from
    here, Plan to get further and Plan to get here
    - Step: what was locked here (Ways to catch it, Backup from …, Go via)
      is let go, the latest first, in either tab; then back leaves. The ride
      the screen was opened on is no step: back from it alone leaves, and
      a ride locked in its place gives way to it again
    - Mesh: ride sheet (Ways to catch it, Backup from where it gets off,
      Ride details → Connection info) and station sheet (Go via, Backup from here) — back
      closes the sheet
      - "From where?" sheet (Ways to catch it, when the journeys shown start
        from more than one place) — *the ride sheet closes first*; back
        closes it and searches nothing
    - Itinerary detail. A result that is saved, in either tab or in a trip's
      Mesh, opens the whole plan it is saved as, with its trip's plans to
      switch between, as from Saved trips; one that is only a part of a plan
      (joined on to it) opens that plan scrolled to the part. Which plan is
      looked up in one place, `SavedJourney`
      (`lib/models/saved_journey.dart`)
      - Itinerary map (a leg, or the whole trip). A walk on the line that is no
        part of a change opens it at once
        - Stop departures sheet → Connection info
      - Change sheet (a change on the line, a way by bike or car, or what an
        operator says about a walk) — back closes it; an option closes it first
        - Itinerary map (Show the way on the map)
        - Itinerary list in the Mesh (Backup from here), or the ways out of a
          change that can't be made, as below
        - All signs sheet
      - Way back sheet (the sign of another way that gets back on a later train
        of this one) — back closes it; Switch *replaces this screen at once*
        - All signs sheet
      - All signs sheet (at the end of the page)
      - Connection info (a ride, once it is open)
        - Itinerary map → …
      - Stop departures sheet → Connection info
      - Itinerary list in the Mesh from a ride → Itinerary detail → … (no end, on
        purpose: every level may be the one the rider wants back to).
        "Backup from here" at a change opens it; saves there go into
        this journey's trip. For a part of a saved plan it is that whole
        plan, from its start, that a backup is searched for
      - Plan sheet (long press on any plan's tab, the open plan's
        too: the sheet a plan's ⋯ opens in the trip sheet) — back closes
        it; a change that takes away the plan shown (its Remove, or keeping
        only another) *replaces this screen at once with Plan A of what is left*
        - Another plan of the same trip (its Open)
        - "Remove Plan B" sheet (its Remove, where more than one part of the
          plan is no other plan's: a way to a train others ride too, and a way
          on from it) — back removes nothing; a card takes that part alone out
          of the plan, the last row all of it. Either way what is left takes
          this screen's place as above
      - What is left of the trip (the bookmark of a saved plan, which removes
        it, after the "Remove Plan B" sheet where that asks) — *Plan A replaces this screen at once*, as after its tab's
        Remove; the only plan of a trip stays on screen, no longer saved
      - Another plan of the same trip (its tab, Switch at its row on the
        line, or a plan sheet's Open), or a way its plans make together that
        nobody has saved (Switch) — *replaces this screen at once, with no
        slide: switching is sideways, so back goes where this plan's detail
        would have gone*. Saving such a way (its dashed tab, the bookmark)
        *replaces it at once with the plan it now is*
      - "Add to a saved trip?" dialog (from the bookmark) — back cancels and
        saves nothing
      - "Extend plans to …?" / "Start plans from …?" dialog (from the
        bookmark, when the journey goes on from where a saved trip ends, or
        leads to where it starts; "Extend trip to …?" / "Start trip from …?"
        for a trip of one plan) — back cancels and saves nothing
        - Trip Mesh View (every plan picked): the trip's plans in the Mesh,
          as Itinerary list → …
        - The joined trip's plan (one plan picked) — *replaces this screen
          at once, as switching plans does: the stretch alone is no longer
          what was saved*
      - "Add as Plan B?" dialog (from the bookmark, when the journey gets to
        a change of a saved plan in time for its next train, or leaves from
        one; also for a journey looked for as another plan of that trip) — go
        on with that plan from there, or add the journey as it is; back
        cancels and saves nothing
        - The new plan (joined, or in the trip's place) — *replaces this
          screen at once*
      - Trip Mesh View (the Mesh button, on any trip that can be saved):
        the trip's plans in the Mesh, or the journey alone, as Itinerary
        list → … ; a save there is another plan of the trip (for a journey
        not saved yet, which becomes Plan A)
      - "Which plans go further?" / "Which plans start earlier?" dialog
        (Plan to get further › / Plan to get here ›, on a trip whose plans
        end, or start, at different stations) — back cancels
      - Destination search (Plan to get further ›) or origin search (Plan
        to get here ›), after the dialog if there was one
        - Itinerary list in the Mesh for the ways on from the trip's end (or
          to its start), at once, with the stored default options: the trip
          is in it, locked from its last ride on (or ways to catch its
          first) — back returns to the place search, then to this itinerary
          - Change search (the line above the results): the search card on
            a page, the trip's own end fixed — back returns to the results;
            Search *replaces the results at once with the new search's*,
            the trip still locked
          - Itinerary detail → … ; a save there or in the Mesh joins on to
            this trip without asking, *closes everything back to this
            itinerary, and replaces it at once with the trip as it now is*
      - Itinerary list, find alternatives: Search again or Find alternatives
        on a trip that is over or has changed, and where nothing carries on
        Other ways from where you are or Search this trip again — *clears down
        to Routing first, so back lands where the search can be changed*
      - Share sheet
  - Itinerary detail (a recent trip) — as above, on the journey as it was
    opened, also where that is only a part of a saved plan: its Mesh is then
    the saved trip's
  - Vehicle on the map → Stop departures sheet → Connection info
  - Stop card → Timetable — *switches to the Timetables tab with the stop
    picked; back clears the stop, then returns to Routing*
- **Timetables** (tab; back: steps below, then to Routing)
  - Steps, innermost first: the stop search opened from the picked stop's
    name closes, back to its departures as they were → the picked stop is
    cleared. Picking another stop shows its departures from now, with
    nothing of the last one to go back to
  - Connection info
    - Itinerary map
- **Saved trips** (tab; back: to Routing)
  - Itinerary detail — as under Itinerary list; a trip's card opens Plan A,
    a plan's row opens that plan
  - Trip Mesh View (the Mesh icon on the card of a trip with several plans):
    the trip's plans in the Mesh, as Itinerary list → …
  - Trip sheet (long press or ⋯) — back closes it
    - Itinerary detail of a plan (its Open)
    - Trip Mesh View (View in Mesh, on a trip of several plans) — *closes
      the sheet first*
    - "Remove Plan B" sheet (Remove of a plan) — *closes the sheets first*; as
      on an itinerary, back to this list
  - "Remove Plan B" sheet (a plan dragged to the bin) — as there
- **Settings** (tab; back: to Routing)
  - Location
  - Appearance
    - Choice sheet (App theme, Map style, Search options open)
  - Search options
    - Quick access → Name & icon dialog → Icon picker; a mode's “Move to”
      sheet
    - Choice sheet (Hills)
  - Advanced
    - Choice sheet (Log level)
    - Request log
      - Request detail
    - Runtime logs (Android only)
  - Calendar (Android only)
  - Geo data
    - Choice sheet (Export as)
    - Import places — *opened once a picked file is read*
  - Transportia+ backup
    - Restore dialog — *opened once a picked file is read; a restore restarts the app*
  - About
  - Legal
  - Developer info (hold the logo)
  - Logo game (tap the logo five times)

## From outside the app

- **A shared trip link** opens a loading screen, which replaces itself with
  Itinerary detail: back skips the loading screen. It shows the journey the
  link carries, as a recent trip does, not the longer trip it may be saved
  as a part of.
- **A geo: link** clears down to Routing and opens Itinerary list over it,
  like find alternatives.
