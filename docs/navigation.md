# Navigation

How the app moves between screens, and where back takes the rider. Add a new
path here in the same commit that adds it.

## Two kinds of back

- **Leaving a screen** slides it back out the way it came. Every screen is
  opened with `context.openScreen`, every sheet with `context.openSheet`
  and every dialog with `context.openDialog` (`lib/navigation/routes.dart`),
  so this is the same everywhere.
- **A step** undoes something on the screen you are on — a picked stop, a
  card over the map, a tab other than routing — and is instant. Steps are
  declared with `BackStep` (`lib/navigation/back_step.dart`); one press undoes
  the innermost step that is showing.

The on-screen back button and the system back take the same path.
`test/navigation_guard_test.dart` fails on any other way of doing either.

## The tree

Each screen goes back to the one it hangs from. Sheets stay open under a
screen opened from them, so back returns to the sheet. Exceptions are marked.

- **Routing** (tab; back: steps below, then leaves the app)
  - Steps, innermost first: focused vehicle → quick settings → stop card →
    long-press pin → search card raised to the top is lowered to where it
    rests → search card lowered over the map is raised again
  - Origin / destination search
    - Map place picker
  - Travel through (hands over each change as it is made)
  - Location settings (when location is blocked)
  - Itinerary list (tabs List and Mesh)
    - Mesh: ride sheet (Ways to catch it, Backup from where it gets off,
      Ride details → Connection info) and station sheet (Go via, Backup from here) — back
      closes the sheet
    - Itinerary detail
      - Itinerary map (a leg, or the whole trip)
        - Stop departures sheet → Connection info
      - Connection info (a ride)
        - Itinerary map → …
      - Stop departures sheet → Connection info
      - Itinerary list, graph from a ride → Itinerary detail → … (no end, on
        purpose: every level may be the one the rider wants back to). The
        change rows' "Backup from here ›" opens it; saves there go into
        this journey's trip
      - Another plan of the same trip (switcher segment or branch card) —
        *replaces this screen at once, with no slide: switching plans is
        sideways, so back goes where this plan's detail would have gone*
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
      - "Add as Plan B?" dialog (from the bookmark, when the journey leaves
        a change of a saved plan while it is under way, or gets to one after
        it left) — back cancels and saves nothing
        - The new plan (Add as Plan B) — *replaces this screen at once*
      - Trip Mesh View (the Mesh button, on a trip of several plans): the
        trip's plans in the Mesh, as Itinerary list → …
      - Routing, with the trip's end (Plan to get further ›) or start (Plan
        to get here ›) filled in and the other field's search open — *clears down to
        Routing first, as find alternatives does; saves from that search join
        on to this journey*
      - Itinerary list, find alternatives — *clears down to Routing first, so
        back lands where the search can be changed*
      - Share sheet
  - Itinerary detail (a recent trip) — as above
  - Vehicle on the map → Stop departures sheet → Connection info
  - Stop card → Timetable — *switches to the Timetables tab with the stop
    picked; back clears the stop, then returns to Routing*
- **Timetables** (tab; back: clears a picked stop, then to Routing)
  - Connection info
    - Itinerary map
- **Saved trips** (tab; back: to Routing)
  - Itinerary detail — as under Itinerary list; a trip's card opens Plan A,
    a plan's row opens that plan
  - Trip sheet (long press or ⋯) — back closes it
    - Itinerary detail of a plan (its Open)
    - Trip Mesh View (View in Mesh, on a trip of several plans) — *closes
      the sheet first*
- **Settings** (tab; back: to Routing)
  - Location
  - Appearance
  - Search options
    - Quick access → Name & icon dialog → Icon picker
  - Advanced
    - Request log
      - Request detail
    - Runtime logs (Android only)
  - Calendar
  - About
  - Legal
  - Developer info

## From outside the app

- **A shared trip link** opens a loading screen, which replaces itself with
  Itinerary detail: back skips the loading screen.
- **A geo: link** clears down to Routing and opens Itinerary list over it,
  like find alternatives.
