# Icons

What a review of every icon in the app found, what is decided, and what is
still open. Read against `master` at 906ded7 and on an Android device.

**Nothing here is built yet.** No icon code changes until the PRs open today
(#188, #189, #191, #194, #195) are merged. Then check the list below against
`master` again: those PRs move some of these icons.

## Decided

1. One class gives the whole app its icons, by meaning and not by shape. The
   rules for good icons are its doc comment.
2. `AGENTS.md` gets one short line telling agents to read those rules before
   they touch an icon.
3. Removing an icon changes how a screen is built. Every removal is drafted
   with `linux/drafting/` and approved before it is written.
4. The Mesh does not get `kanban`. Its icon has to show paths that fork and
   merge, as the Mesh itself does.
5. Lucide first. Our own drawings, in `assets/icons/`, are the last resort.
6. The icons under "How it works" stay (38). They break up a wall of text, and
   on the Calendar page they show which case applies to the chosen calendar.
7. The info tags on a ride stay as they are (39). They get reworked as a whole
   in #198.
8. The clock above the duration stays (40), in the itinerary header and on the
   journey map: departure and arrival have a label, the duration has only that.
9. The export formats keep their icons (43). GPX and GeoJSON are fine; KMZ and
   KML need better ones.

## Open

- **The Mesh icon.** Lucide has none that forks and merges and stays readable:
  - `git-fork` flipped: one path that splits in two. Crisp at 16 px, but only
    half the idea.
  - `diagram-sankey`: does both, but its ribbons blur together at 16 px.
  - `split` and `merge`: one half each, and the Mesh already uses `split` for
    "Backup from…".
  - Our own: one path that forks and comes together again.
- **Which of the numbered changes below to make.** They are suggestions; none
  is approved one by one yet.

## The class

Working name `UiIcons`, in `lib/theme/ui_icons.dart`. `AppIcons` is taken: it
turns the icon names a rider's favourites are saved with into icons, and stays
as it is.

- Members are named after what they mean: `UiIcons.mesh`, `UiIcons.changes`,
  `UiIcons.duration`. Two meanings are two members, even if they share a glyph
  for now.
- Transport modes stay in `kModeLooks`, which is already the one place for
  them.
- A test in the manner of `test/navigation_guard_test.dart` fails on
  `LucideIcons.` anywhere but the class, `kModeLooks`, the saved-name table and
  the picker's catalogue.
- The first commit moves every icon over and changes none, so that it can be
  checked by the screens looking the same. The changes below come after it.

Its doc comment:

```dart
/// Every icon the app draws, by what it means.
///
/// An icon lets a rider recognise a thing or an action at a glance. Before
/// adding, changing or reusing one, check that it is:
///
/// 1. Clear: one idea, by a familiar metaphor (magnifier = search).
/// 2. Simple: only the detail it needs, with a silhouette of its own.
/// 3. Consistent: the same stroke, corners, perspective and fill as the rest,
///    and one meaning in the whole app. Look here first: a thing that has an
///    icon keeps it, and an icon that has a meaning gets no second one.
/// 4. Legible: crisp at its smallest size (16 to 24 px), light and dark.
/// 5. Accessible: enough contrast, a tap target of 44 to 48 px, a label for
///    screen readers, and never told apart by colour alone.
/// 6. Purposeful: it helps scanning or saves room. If it only decorates,
///    leave it out; if it could mean two things, put a word beside it.
///
/// Take it from Lucide. Draw our own (`TransportiaIcons`) only when Lucide
/// has nothing that says it.
```

The line for `AGENTS.md`, under UI Changes & Screenshots:

```md
- Before adding, changing or removing an icon, read the rules on `UiIcons`
  (`lib/theme/ui_icons.dart`); icons come from there, never from `LucideIcons`.
```

## Accessibility

Found on the way; none of these is only a swapped icon:

- The four icons of the navigation bar have no label, on screen or for a
  screen reader.
- The map icon in the itinerary header can only be tapped on its own 16 px.
- The dot on a saved trip tells its states apart by colour alone.
- The lock on a held ride in the Mesh is 9 px.
- The Pace button is a gauge without a word, beside a labelled "Step-free".

## Suggested changes

Names are Lucide's. "Turned" and "flipped" are the glyph rotated by a quarter
and a half.

### Same icon, different things

| # | Where | Now | Suggested | Why |
|---|---|---|---|---|
| 1 | Mesh | `route` | `git-fork` flipped | Tab, saved trip button, itinerary header, Appearance. Today it is the Search tab's icon. Not decided: this is the closest in Lucide, but it only forks. See 50. |
| 2 | Timetables | `clock` | `list-clock` | Nav tab, "View full timetable", "Departures near you". A bare clock already means time of day. |
| 3 | Durations | `clock` | `timer` | Time budget to and from the station. #191 already uses the timer for "Shortest trip". |
| 4 | Off schedule (results) | `clock` | `clock-alert` | A delay count should not look like a neutral time. |
| 5 | Extra time per transfer | `clock-4` | `clock-plus` | Draws the same as the plain clock today. |
| 6 | Stops on the map | `map-pin`, `map-pin-off` | `signpost` | Quick button, quick settings, stop sheet. Signpost is already the app's icon for an unknown stop. The pin stays for places. |
| 7 | Settings: Location | `map-pin` | `locate-fixed` | Same icon as "My Location". |
| 8 | Address in search results | `locate-fixed` | `map-pin` | Looks like "you are here" today. |
| 9 | Ways to catch a ride (Mesh) | `lock` | `merge` flipped | Mirror of the fork used for "Backup from…". The lock stays for a ride that is held. |
| 10 | Rented vehicle in a trip | `car-taxi-front` | `bike`, `scooter`, `car` | A shared bike shows as a taxi. The vehicle type is in the trip data. Taxi then means on demand only. |
| 11 | Own car in a trip | `car-front` | `car` | The search options draw it from the side. The front view is left for ride sharing. |
| 12 | Flexible service | `route` | `car-taxi-front` | It is an on-demand ride, and "route" says nothing about a vehicle. |
| 13 | "Start trip from…?" dialog | `flag` | `map-pin-plus` | The flag is the destination everywhere else, and this adds a start. |
| 14 | Floor in place details | `layers` | `building` | Layers means a trip with several plans. |
| 15 | Park & ride | `parking-meter` | `square-parking` | The usual road sign. |
| 16 | Drop-off | `parking-meter` | `car` | Nobody parks there. |

### Same thing, different icons

| # | Where | Now | Suggested | Why |
|---|---|---|---|---|
| 17 | Changes | `repeat`, `waypoints` | `arrow-left-right` | Count in results and itinerary, "Maximum changes". The trip timeline already uses these arrows. Repeat reads as "loop". #191 adds more of it. |
| 18 | Fares and tickets | `banknote`, `coins` | `ticket` | Results already use the ticket; the itinerary and connection pages don't. |
| 19 | Search and map options | `settings-2` | `sliders-horizontal` | Settings tile and map button; the search card already uses sliders. The backup list's "Settings and servers" row gets the gear. |
| 20 | Save button in the Mesh | `bookmark-plus` | `bookmark` | Same action as the outline bookmark in the list. Keep the plus for "A new trip". |
| 21 | Hints | `circle-alert` | `info` | "No providers set", "Logging is off". For the failed shared trip use the triangle, like other load errors. |
| 22 | Missed change, cancelled ride (top notice) | `triangle-alert` | `octagon-alert` | The notice on the ride itself uses the octagon. Triangle is caution, octagon is broken. |
| 23 | Origin / Destination on the map | `arrow-up-from-dot`, `arrow-down-to-dot` | `circle-dot`, `flag` | Matches the trip's own start and end. Also for the start pin on the map. |
| 24 | "Other" vehicles | `circle`, `sparkles` | `shapes` | Quick access already uses the shapes. |
| 25 | Unspecified transit | `network` | `train-front` | Same as the "Public transport" stage. Network looks like computers. |
| 26 | Locate button | `locate` | `locate-fixed` | Same as "My Location". |
| 27 | Edit a favourite | `ellipsis-vertical` | `ellipsis` | Saved trips use the horizontal dots. |
| 28 | "Add as Plan B?" dialog | `git-branch` | `split` flipped | The same idea as a backup. |
| 29 | Everything about logs | `clipboard-list`, `file-clock` | `scroll-text` | Three icons for one topic in Advanced. For "Copy canvas data" use the copy icon its button has. |
| 30 | Saved places in a backup | `map-pin` | `heart` | They are saved with the heart. |

### Not clear

| # | Where | Now | Suggested | Why |
|---|---|---|---|---|
| 31 | From the station, set separately | `link-2` turned | `unlink-2` turned | Linked and unlinked differ only by colour today. |
| 32 | Auto-center on the map | `compass` | `navigation` | A compass suggests "north up". |
| 33 | Avoid inclines: none, small, large detours | `move-right`, `corner-right-up`, `route` | `move-right`, `spline`, `waypoints` | Each step bends more. The middle one now reads as "turn up". |
| 34 | Search options open: "All options" | `sliders-horizontal` | `chevrons-up-down` | Pairs with the collapsed icon of "Summaries"; its own card has the sliders too. |
| 35 | Export / import places | `file-output`, `file-input` | `file-up`, `file-down` | The two differ only by a small arrow pointing left or right. Up is out, down is in. |
| 36 | Backup | `database-backup` | `archive` | Its arrow says "restore". The archive box pairs with the one for restoring. |
| 37 | Share as text | `list-ordered` | `text` | It shares prose, not a ranking. |

### Remove (each needs an approved draft)

| # | Where | Now | Suggested | Why |
|---|---|---|---|---|
| 38 | "How it works" lines | `lock` on Backup | `lock-open` | All other icons stay. A closed lock beside "not encrypted" says the opposite. Not decided. |
| 39 | Detail chips on a ride | `building`, `route`, `ruler`, `link` | keep for now | The tags need a rework, not other icons: #198. |
| 40 | Above the duration in the itinerary header | `clock` | keep | Without it nothing says that the number is a duration. |
| 41 | "Using your defaults" / "Changed" | `settings-2`, `pencil-line` | remove | Keep only the check when saved. |
| 42 | Second check on "Saved" in the Mesh | `check` | remove | The bookmark already has one. |
| 43 | Export format list: KMZ, KML | `file-archive`, `file-code` | `package`, `package-open` | KML is KMZ unzipped. GPX and GeoJSON keep theirs. Not decided. |
| 44 | Credits, "Data collected" | `route`, `map`, `palette`, `database` | remove | Palette is Appearance, route is Search. |
| 45 | "Show faster routes", log privacy warning | `eye` | remove | The link needs none; the warning should have the normal triangle. |
| 46 | "Off" versions beside a switch | `map-minus`, `eye-off`, `locate-off`, `vibrate-off` | remove | The switch shows it. Other settings keep one icon. |
| 47 | On every saved trip card | `bookmark` | remove | #189 already does this, and the one on recent trips. |

### May need our own drawing

| # | Where | Now | Suggested | Why |
|---|---|---|---|---|
| 48 | No reservation needed | `ticket-x` | own drawing | Reads as "no ticket". Lucide has no seat with a slash; its armchair is the closest base. |
| 49 | Funicular | `cable-car` | own drawing | Same as an aerial lift, but it runs on rails. Low priority. |
| 50 | Mesh | `route` | own drawing | Paths that fork and merge again. Lucide's only one, diagram-sankey, is unreadable at 16 px. |

## Open PRs this touches

- #191 adds `repeat` for changes (17) and a flag for "First to arrive"; the
  flag is the destination everywhere else.
- #189 already drops the icons on saved and recent trips (47).
- #194 replaces the launcher icon, so that was not reviewed. The web, macOS and
  Windows app icons are still Flutter's defaults.
