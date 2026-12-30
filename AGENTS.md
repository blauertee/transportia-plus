# Repository Guidelines

Transportia+ is a public transport app in Flutter. It plans journeys with
Transitous (MOTIS), keeps them as trips with backup plans, and helps the rider
on the way.

## What the App Stands For
- The rider sees how a journey really hangs together at a glance. Draw order,
  connection, risk and state; keep words for names, times and numbers. A
  sentence that explains the screen is a sign the drawing isn't done.
- One sign has one meaning, the same on every screen.
- Never write off a plan that might still work, nor offer one that has surely
  gone. When the app can't know, the plan stays open.
- Go by the clock and live times. Don't guess where the rider is, or decide
  for them that they caught a train; a tap of theirs does.
- Planning and being on the way are one: delays make riders plan again all the
  time. No separate modes.
- Saved trips, the itinerary and the Mesh never contradict each other. What
  is cancelled, missed, tight or still works is judged in one place
  (`lib/utils/changeover.dart`, `still_works.dart`), never again on a screen.

| Word | Means |
|---|---|
| Trip | what the rider saved to get somewhere, with one or more plans |
| Plan | a whole journey from start to end, with a letter; Plan A is the one they mean to take |
| Way | any way to go, saved or not. Where two plans ride the same train, every way to it goes with every way on from it; worked out, not stored |
| Backup | a plan for when a change of another one fails |
| Mesh | the view with journeys side by side on a time axis |

## Before You Change Something
- Read why it is so: `git log -S`, `git blame`, the PR and its issue. Most
  details here were decided for a reason you can look up. If you undo one, keep
  what it solved and say how in the PR.
- Reproduce a bug with a failing test, then fix the cause, not the one screen
  it showed on.
- A product question the request doesn't answer is the owner's: finish the
  rest, then ask.

## Project Structure
- `lib/api/` is the only place that talks to `package:http`: the Transitous
  client, and Nominatim for place details.
- `lib/models/transitous/` mirrors the MOTIS schema; app models sit above it.
- `lib/utils/` is pure: no widgets, no `BuildContext`. Shared logic belongs
  here, with tests.
- `lib/navigation/`, `lib/migrations/` and `lib/test_links/` have rules of
  their own: see Navigation, Storage & Migrations and `docs/test-links.md`.
- `linux/drafting/` renders app screens to PNGs, nothing to do with the Linux
  runner beside it; see its README.
- `docs/` holds the screen tree (`navigation.md`), how journeys get along with
  MOTIS (`motis-journeys.md`), when a change counts as missed
  (`change-states.md`), when two trip ids are one train (`one-train.md`),
  what each icon means (`icons.md`), and the measurements behind tuned
  constants.

## Code
- `flutter analyze` and `dart format .` must be clean, not merely no worse.
- Log through `AppLog` (`lib/utils/app_log.dart`), never `print`.
- Prefer guard clauses; four early returns beat one nested chain.
- Split a `build` deeper than ~8 levels into a private method or a `StatelessWidget`.
- Never dispatch on a running index; build a list of section builders and index into it.
- Name the condition, not the branch: `if (position.isAtStop)`, not `if (a && b && i == c)`.
- Lift logic duplicated across unrelated files: pure helpers to `lib/utils/`; shared UI to `lib/widgets/`; shared computation onto the model.
- Keep `MainActivity.kt` to engine wiring; each native (Kotlin) helper gets its own file beside it.
- Give a shared widget its variants as named constructors (`SelectableTick.large`), not optional-argument piles.
- Merging drifted copies: unify on the better behaviour; say so in the commit.
- Name literals that are thresholds, intervals, limits, conversion factors, tolerances or meaningful indices.
- Leave widget dimensions inline; name one only where two things must agree on it.
- Scope constants where used: file-level `_k…`; `static const` on the class; `lib/theme/` app-wide.
- Comment why code is as it is; delete comments describing what it used to be.
- Keep comments on constraints still live, even when they read as history.

## Look
- Text takes a format from `lib/theme/text_formats.dart`, or a role from
  `app_text.dart` built on one. `test/theme/text_formats_test.dart` fails on
  any `fontSize` or `fontWeight` written outside `lib/theme/`.
- Text is regular. Bold is for headings and the start and finish of a
  search; medium for the one line of a card or stop to land on (a station,
  a saved trip's name) and for labels on buttons and line badges. Other
  emphasis comes from colour.
- Quiet text is `AppColors.muted` or `AppColors.faint`; fainter is for what
  is over, taken or switched off.
- Text grows with the phone's setting through one app-wide scaler
  (`readable_text_scaler.dart`). Don't scale, clamp or fix the height of text
  on a screen; stack a row by `isTextLarge` when it runs out of room.
- Labels on an accent fill are `AppColors.onFill`, never white.
- Before drawing one of these again, use the shared one: `AppButton`,
  `TextAction`, `GroupHeading`, `SettingsCard` with `SettingsTile`,
  `ActionSheetCard`, `OverlayDialogCard`, `JourneyBars` for a journey's
  rides in a row.
- Which transport type matters more, when only some can be named or drawn, is
  `kTransitModeRanking` (`lib/models/transit_mode_ranking.dart`). Ask it by
  `mode.rank`; don't write another order.
- A time is shown by the clock of its place, never the phone's: give
  `formatTime`, `formatDate` or `TimeText` the place's `tz`. They add "GMT+1"
  where that clock isn't the phone's. Durations and every judgement go by the
  moments themselves. `test/place_clock_guard_test.dart` fails on `toLocal()`.
- Titles and labels are in sentence case and British English.
- Before adding, changing or removing an icon, read the rules on `UiIcons`
  (`lib/theme/ui_icons.dart`); icons come from there, never from `LucideIcons`.
- Render any change the user can see with `linux/drafting/`, before and after,
  look at every picture yourself, and send them.
- For a bigger redesign, send drafts before writing tests or wiring it up; the
  design usually moves once the owner sees it.

## Journeys & MOTIS
The reasons and the details are in `docs/motis-journeys.md`.
- Every journey the app shows or keeps as one trip must be one MOTIS accepts as
  an itinerary, so that its share link works in every MOTIS app.
- Put a journey together only through `JourneyGraphService.planWhole` /
  `takePlanned`: the planner plans it whole. Where it can't, leave the journey
  out and tell the rider; never keep it without its walk.
- MOTIS doesn't check that a change can be made. `everyChangeFits` does.
- A new way to build or change a trip ships with a test that it gets an id, and
  is checked against Transitous before it is called done.
- Ids don't settle what is the same. Feeds and operators name one station or
  one train differently, and a new timetable renumbers trips. Use the shared
  helpers that compare them.
- Until #190 is decided, add no more cleanup of text from the API (names of
  stations, tracks and lines, headsigns) that is made for a language, country
  or operator: no word lists, abbreviations or stripped words. If you find a
  case that needs it, leave a comment on #190 instead: the field, an example,
  the screen.
- A walk's times are from when the planner was asked. After a train that is
  late they are stale until moved with it.

## Navigation
- A screen is a function: what it needs goes in through its constructor, one
  typed answer comes out, null means the rider went back.
- What opens mixes in `Screen<R>`, `Sheet<R>` or `Dialog<R>`, with `R` its
  answer, or `Never` when it is only looked at. Open it with `context.open`,
  end it with `widget.answer(context, …)`, go back with `context.goBack`.
- Chain steps with `first.followedBy((answer) => next)`.
- What the rider is doing across several screens is a `Task`
  (`context.start`, `context.task`). A new kind of journey through the app is
  a new `TripTask`, not a flag on the screens it passes.
- Go to another tab with `context.goToTab`. Never hand something to another
  screen through a global.
- Widgets that are part of a screen keep using callbacks.
- Catch back only with `BackStep`.
- `test/navigation_guard_test.dart` fails on any other way to open, close or
  catch back.
- Add each new path to `docs/navigation.md`, and each new screen to
  `kTestScreens` (`lib/test_links/test_screens.dart`).

## Tests
- Run the tests that cover your change before each commit. CI runs the whole
  suite on the PR; it has to pass before you call the work done.
- For API code, inject an `http.Client` into `TransitousClient` and drive it
  with `MockClient` from `package:http/testing.dart`. Parse tests read the real
  captures in `test/fixtures/transitous/`, not hand-written JSON; see the README
  there before capturing again.
- Always test: logic in `lib/utils/`; two implementations merged into one;
  anything with an index, boundary or clock; the empty and degenerate cases.
- Pass the clock in (`DateTime? now`); never call `DateTime.now()` in a test.
- Seed old-version storage with literal key names, not `PrefsKeys`; constants
  move, released key names do not.

## Storage & Migrations
- SharedPreferences is the only store; no database.
- Every push to `nightly` is a release: friends' phones run it and keep its
  storage. A change to what is stored (keys, value formats, JSON shapes) is
  therefore always a new version.
- Every storage change bumps the version in `pubspec.yaml` (1.0.4 → 1.0.5)
  and adds one migration step from the previous version to it, in the same
  commit. Changes that store nothing new don't bump it.
- Once per release: if master's version is already bumped and that version
  has not reached `nightly` yet, extend its step instead of bumping again.
- Steps live in `lib/migrations/`, one class each, listed oldest first in
  `StorageMigrations`; an install runs every step between the version that
  wrote its storage and the running one. Drop a step only once no install
  can still be on its `from` version.
- The stamp is `PrefsKeys.storageVersion`; nightly builds stamp their full
  name (1.0.5-dev.41), which counts as 1.0.5.
- Upgrade only; downgrades are unsupported and leave storage alone.
- Migrations run from `main()` before `runApp`; services read storage lazily, so anything later is a race.
- Migrations must be idempotent, and must not throw past their own boundary.
- No version suffixes in key names.
- Old key names live in the migration as literals, not in `PrefsKeys`.
- The version name may go down; the versionCode never does (nightly uses
  the workflow's run number). `AppVersion` reads the package.
- Adding a key whose absence means its default needs no migration and no version bump; renaming, removing or reshaping stored data does.

## Branches, PRs & Issues
- Open PRs against `master`. `nightly` is updated from it by PR, and every push
  to `nightly` is a release to friends' phones through the F-Droid repo.
- Never push or merge to `master` or `nightly` yourself; leave merging to the
  owner.
- Commits: a short subject in the imperative ("Improve welcome transition").
- A PR says in plain, short words what was wrong for the rider, what happens
  now and why it is done this way, with an example. Add the test plan, anything
  not tested, and what it means for storage and MOTIS.
- A visible change comes with before and after pictures: single phone screens,
  each with why this example was picked.
- Issues are brief: what happens, what should happen, a picture, where in the
  code. Labels: `ui` changes what the user sees and needs a draft first;
  `quickfix` is clear, easy and has only one sensible solution; `map` and
  `graph-view` (the Mesh) name the screen.

## Worktrees
- Several agents work on this repo at once, each in its own git worktree.
  Reuse a free one before making a new one; every extra checkout is another
  folder and another set of Flutter build caches.
- A worktree is free when `git worktree list --porcelain` does not mark it
  `locked`, `git status` shows no changes, and its branch has nothing left
  to land: its PR is merged or closed, or `git status -sb` shows its
  upstream `[gone]`. If unsure, it is not free.
- To take one: `git worktree lock --reason "<what you're doing>" <path>`,
  then `git fetch` and `git switch -c <new-branch> origin/master` there, and
  `flutter pub get`. Unlock it when your work is pushed.
- Only when none is free, add one beside the main checkout,
  `../transportia-plus-<topic>`, and lock it the same way.
- Never `git stash`: all worktrees share one stash, and a pop can take another
  agent's work. Keep unfinished work in a local commit.
- Never touch a locked worktree or one with changes, and don't work in the
  main checkout unless you were started there; it cannot be locked.
- Leave worktrees outside the main checkout's parent folder alone; the tool
  that made them manages them.

## Privacy
This repo is public, and GitHub keeps what was pushed once.
- Never put anything about the local dev setup or devices (machines, users,
  paths, hardware) into anything that reaches GitHub: commits, branches, PRs,
  issues, comments, CI config or logs. "Tested on an Android device" is as much
  as a PR says.
- Never put real places from the user's own searches, saved places or
  location (coordinates, addresses, street or district names, stop names near
  them, or API captures of those queries) into anything that reaches GitHub.
  Fixtures and examples use public landmarks (Alexanderplatz, Hauptbahnhof) or
  invented data; capture a bug again elsewhere before committing it.
- No secrets or keys.
