# Icons

Which icon the app uses for what, and why it changed (#196). Icons come from
`UiIcons` (`lib/theme/ui_icons.dart`), whose doc comment holds the rules for
them; transport modes from `kModeLooks`. `test/ui_icons_guard_test.dart` keeps
it that way.

Names below are Lucide's. "Turned" and "flipped" are the glyph rotated by a
quarter and a half.

## Decided

1. One class gives the whole app its icons, by meaning and not by shape.
2. Lucide first. Our own drawings, in `assets/icons/`, are the last resort.
   They have one colour and one line width, as Lucide's do.
3. An icon that breaks up a wall of text or stands in for a missing label is
   not decoration, even if the text beside it says the same.
4. Removing an icon changes how a screen is built, so it is drafted with
   `linux/drafting/` and approved first.

## What became what

### One icon meant several things

| # | Where | Was | Now | Why |
|---|---|---|---|---|
| 1 | Mesh: tab, "View in Mesh", Appearance | `route` | our `mesh` | Search has the same icon, and it promises a map. See below. |
| 2 | Timetables: tab, "View full timetable", "Departures near you" | `clock`, `map-pin` | `list-clock` | A bare clock means time. |
| 3 | Time budget to and from the station | `clock` | `timer` | A limit, not a time of day. |
| 4 | Off schedule (results) | `clock` | `clock-alert` | A delay should not look like a neutral time. |
| 5 | Extra time per transfer | `clock-4` | `clock-plus` | It looked the same as the plain clock. |
| 6 | Stops on the map | `map-pin`, `map-pin-off` | `signpost` | Already the icon of an unknown stop. The pin is for places. The button's label and colour say whether they show. |
| 7 | Settings: Location | `map-pin` | `locate-fixed` | As "My Location". |
| 8 | Address in search results | `locate-fixed` | `map-pin` | It looked like "you are here". |
| 9 | Ways to catch a ride (Mesh) | `lock` | `merge` flipped | The mirror of "Backup from…". The lock is for a ride that is kept. |
| 10 | Rented vehicle in a trip | `car-taxi-front` | `bike`, `scooter`, `car` | A shared bike showed as a taxi. Without a known kind it is the scooter. |
| 11 | Own car in a trip | `car-front` | `car` | As in the search options. From the front it is a shared ride. |
| 12 | Flexible service | `route` | `car-taxi-front` | It is an on-demand ride. |
| 13 | Starting a trip earlier | `flag` | `map-pin-plus` | The flag is the destination. |
| 14 | Floor in place details | `layers` | `building` | Layers are a trip's plans. |
| 15 | Park & ride | `parking-meter` | `square-letter-p` | The usual road sign. |
| 16 | Drop-off | `parking-meter` | `car` | Nobody parks there. |
| 17 | "Restoring replaces" (Backup) | `arrow-left-right` | `replace` | The arrows are changes. |
| 18 | "Lines, areas and tracks" (Geo data) | `route` | `line-squiggle` | Route is Search. |

### One thing had several icons

| # | Where | Was | Now | Why |
|---|---|---|---|---|
| 19 | Changes, everywhere | `repeat`, `waypoints` | `arrow-left-right` | The trip timeline already used it. Repeat reads as "loop". |
| 20 | Fares and tickets | `banknote` | `ticket` | As in the results. |
| 21 | Search and map options | `settings-2` | `sliders-horizontal` | As on the search card. "Settings and servers" in a backup has the gear. |
| 22 | Save button in the Mesh | `bookmark-plus` | `bookmark` | The same action as in the list. The plus is for "A new trip". |
| 23 | Hints | `circle-alert` | `info` | "No providers set", "Logging is off". A shared trip that fails to load has the triangle, as other load errors. |
| 24 | Missed change at the top of a trip | `triangle-alert` | `octagon-alert` | As on the ride itself. Triangle is caution, octagon is broken. |
| 25 | Origin and destination on the map | `arrow-up-from-dot`, `arrow-down-to-dot`, `map-pin` | `circle-dot`, `flag` | As a trip's own start and end. |
| 26 | "Other" vehicles | `circle`, `sparkles` | `shapes` | As in quick access. |
| 27 | Unspecified transit | `network` | `train-front` | Network looks like computers. |
| 28 | Locate button | `locate` | `locate-fixed` | As "My Location". |
| 29 | Edit a favourite | `ellipsis-vertical` | `ellipsis` | As on saved trips. |
| 30 | "Add as Plan B?" | `git-branch` | `split` flipped | The same idea as a backup. |
| 31 | Everything about logs | `clipboard-list`, `file-clock` | `scroll-text` | Three icons for one topic. |
| 32 | "Show copy canvas data button" | `clipboard-copy` | `copy` | The icon the button has. |
| 33 | Saved places in a backup | `map-pin` | `heart` | They are saved with the heart. |

### Not clear

| # | Where | Was | Now | Why |
|---|---|---|---|---|
| 34 | From the station, set separately | `link-2` turned | `unlink-2` turned | Linked and unlinked differed only by colour. |
| 35 | Auto-center on the map | `compass` | `focus` | A compass says "north up". |
| 36 | Avoid inclines: small, large detours | `corner-right-up`, `route` | `spline`, `waypoints` | Each step bends more than the one before. |
| 37 | Search options open: "All options" | `sliders-horizontal` | `chevrons-up-down` | The opposite of "Summaries", and drawn so. |
| 38 | Export and import places | `file-output`, `file-input` | `file-up`, `file-down` | They differed by a small arrow left or right. |
| 39 | Export as KMZ and KML | `file-archive`, `file-code` | `package`, `package-open` | KML is what is inside a KMZ. |
| 40 | Backup | `database-backup` | `archive` | Its arrow said "restore". Pairs with the box for restoring. |
| 41 | "The file is not encrypted" (Backup) | `lock` | `lock-open` | A closed lock says the opposite. |
| 42 | Share as text | `list-ordered` | `text` | It shares prose, not a ranking. |
| 43 | No reservation needed | `ticket-x` | our `seat-off` | It read as "no ticket". Lucide has no train seat. |

### Gone

| # | Where | Was | Now | Why |
|---|---|---|---|---|
| 44 | "Using your defaults", "Changed for this search" | `settings-2`, `pencil-line` | none | Only "Saved" keeps its check. |
| 45 | "Saved" in the Mesh | second `check` | none | The bookmark has one. |
| 46 | "Show faster routes" | `eye` | none | The link is clear without. |
| 47 | Log privacy warning | `eye` | `triangle-alert` | What every warning has. |
| 48 | A setting that is off | `map-minus`, `eye-off`, `locate-off`, `vibrate-off` | as when on | The switch shows it. |
| 49 | Open source credits | `route`, `map`, `palette` | the projects' logos | The icons had other meanings. |
| 50 | "Data collected" | `database` | none | It only decorated a heading. |
| 51 | Saved and recent trip cards | `bookmark`, `history` | none | Done in #189. |

## Stays on purpose

- **The icons under "How it works".** They break up the text, and on the
  Calendar page they show which case applies to the chosen calendar.
- **The clock above a journey's duration.** Departure and arrival have a
  label, the duration has only that.
- **The tags on a ride,** icons included, until #198 reworks them.
- **The export formats' icons.** GPX and GeoJSON were fine, KMZ and KML
  changed (39).
- **The flag for "First to arrive".** Arriving is what the flag stands for.

## The Mesh

Our own drawing: journeys side by side, running down, and one that changes
from a line to the next between its two stops. That is what the screen shows.
At a glance it reads as a metro line with stops, and beside "List" as a diagram
of the journeys. It has a hint of a git graph, and at 14 px the stops are
small.

Turned down:

- `route` stays with Search. Beside "List" it promises the route on a map.
- `kanban` shows no ways that part and meet, `git-fork` only parts them, and
  `diagram-sankey` blurs at 16 px.
- Our own two ways that meet again looked like a leaf or said nothing to a new
  rider. With an arrowhead, the lines read as "download" or "sort". Columns
  beside a dotted clock look most like the screen, but read as an equalizer.
- Two strengths of one colour, which no Lucide icon has, and an M, which means
  metro.

## Open

- **Funicular.** Shares `cable-car` with aerial lifts, though it runs on rails.
- **App icons on web, macOS and Windows** are still Flutter's defaults.

Found on the way, and not solved by another icon:

- The four icons of the navigation bar have no label, on screen or for a
  screen reader.
- The map icon in the itinerary header can only be tapped on its own 16 px.
- The dot on a saved trip tells its states apart by colour alone.
- The lock on a kept ride in the Mesh is 9 px.
- The Pace button is a gauge without a word, beside a labelled "Step-free".

## Logos

The credits show each project's own logo, from `assets/images/credits/`:

- Transitous: © 2024 Mathis Brüchert, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
- MapLibre: from its website's repository, CC0.
- Lucide: from its repository, ISC.
