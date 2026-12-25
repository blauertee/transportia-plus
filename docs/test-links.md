# Test links

Debug builds open any screen, search for a journey and change what is stored
from a link, and write what is on the screen to a file. A test gets to what
it is about at once and waits for as long as it takes, not for a fixed time.

Other builds have none of this: the link type is only in
`android/app/src/debug/AndroidManifest.xml`, and `kTestLinksEnabled`
(`lib/test_links/test_link.dart`) is a constant that leaves the code out.

## Links

All start with `transportia-test://`. Values in a query are URL-encoded.
Any link takes `token=…`, which the status hands back with how it went.

| Link | Does |
|---|---|
| `status` | Brings the app forward and changes nothing |
| `open/settings/appearance` | Opens a screen; the paths are in `lib/test_links/test_screens.dart` |
| `open/routing`, `open/timetables`, `open/trips`, `open/settings` | Goes to a tab |
| `open/trips/1` | The first saved trip, soonest first and past ones last |
| `open/trips/1/b`, `/map`, `/mesh` | Its Plan B, its map, its plans in the Mesh |
| `search?from=…&to=…` | Searches. An end is a name (the first place found), `lat,lon` or `here` |
| … `&view=list`, `mesh` or `form` | Which results view; `form` only fills in the routing tab, and asks for an end left out |
| … `&time=2026-05-04T09:30&arrive=1` | Leaving then, or arriving by then; without them, now |
| `timetable?stop=…` | A stop's departures, by its name |
| `connection?trip=…` | One vehicle's run, by the server's trip id |
| `storage/dump?file=…` | Writes everything stored to the file |
| `storage/patch?file=…` | Changes the keys the file names |
| `storage/replace?file=…` | Leaves only what the file sets; `{}` is a new install |

A link closes what is open first, then opens its screen over the ones it is
usually reached through. Back works from there as always, but the way there
is not tested: tap through it for that.

## Files

They are in the app's `code_cache/transportia_test/`, which `run-as` can
read and write. `file` is a name in it, `storage.json` when left out.

### Storage

```json
{
  "set": { "show_calories": true, "app_theme": "dark" },
  "remove": ["recent_trips"]
}
```

Any key and any value goes in, unchecked: broken ones, unknown ones and an
older `storage_version`, which the next start then migrates. Only what
storage has no type for is refused, with nothing changed. The type is as
written: `1` is an int, `1.0` a double. Lists of trips and places are kept
as JSON inside a text. The file may be gzipped. A dump has the same form, so
`replace` puts it back.

Where only small files can be written, cut it into `x.1`, `x.2`, … and pass
`file=x&parts=2`.

The app holds much of its storage in memory, so `patch` and `replace`
restart it; `&restart=0` leaves that to a later one. The map's rendering
settings are kept apart and are not part of this.

`test/fixtures/storage/` has some to start from. A dump can hold real
places: never commit one.

### `status.json`

Written twice a second from the first test link on, over restarts, until the
folder is removed.

| Field | Says |
|---|---|
| `run` | Differs after each start of the app |
| `at` | When it was written, in ms: an old one means the app is gone |
| `lifecycle` | `resumed` when the app is in front |
| `link` | The last link's `token`, its `state` (`running`, `restarting`, `done`, `failed`) and `error` |
| `settled` | Nothing is under way and nothing changed for a second |
| `requests`, `loading`, `moving` | What is: requests to a server, a placeholder on the screen, a screen sliding |
| `screen`, `open` | The screen on top, and all of them from the bottom |
| `tab` | The tab, while no screen covers it |
| `nodes` | What a screen reader would be told, in its order |

Each of `nodes` has its `label`, `value` or `hint`, its `rect` in physical
pixels (left, top, right, bottom), what it `can` do (`tap`, `scrollUp`, …),
and, where they apply, `checked`, `selected`, `disabled`, `field`,
`offscreen` (scrolled out of view) and `covered` (behind the keyboard).

## A new screen

Add it to `kTestScreens`, or to the ones reached otherwise in
`test/test_links/test_screens_test.dart`, which fails until it is in either.
