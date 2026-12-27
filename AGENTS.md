# Repository Guidelines

## Project Structure & Module Organization
- `lib/`: application code.
  - `lib/main.dart`: entrypoint; boots `Transportia`.
  - `lib/app.dart`: app shell, routing, locale setup.
  - `lib/environment.dart`: app-wide constants and API version resolution.
  - `lib/api/`: Transitous (MOTIS) client — endpoint registry, HTTP client,
    query formatting — and the Nominatim client for place details. The only
    place that talks to `package:http`.
  - `lib/models/`: app-level models; `lib/models/transitous/` holds the
    response models mirroring the MOTIS schema.
  - `lib/screens/`: UI screens (e.g., `map_screen.dart`, `welcome_screen.dart`),
    with a subdirectory per screen large enough to be split up.
  - `lib/services/`: platform/data services (e.g., `location_service.dart`).
  - `lib/navigation/`: how screens, sheets and dialogs open and answer, what
    the rider is doing across them, and how back is caught; see Navigation.
  - `lib/test_links/`: links that open any screen and change storage, and the
    status file a test reads; debug builds only. See `docs/test-links.md`.
  - `lib/migrations/`: storage migration steps, run as a chain; see Storage & Migrations.
  - `lib/utils/`: pure helpers — no widgets, no `BuildContext`. Shared logic
    belongs here.
  - `lib/widgets/`: reusable UI components (e.g., `route_field_box.dart`),
    grouped into `journey/`, `map/`, `options/`, `search/`, `buttons/` and
    `skeletons/`.
  - `lib/providers/`, `lib/theme/`, `lib/constants/`, `lib/animations/`:
    app state, colours, preference keys, shared curves.
- `changelogs/`: what is new in each stable release; see Changelogs.
- `.github/scripts/`: what the release workflow runs; see Branches & Releases.
- `docs/`: audit trackers (`doc-contradictions.md`, `unused-code.md`),
  the measurements behind tuned constants (`geocode-place-bias.md`) and the
  screen tree with its back routes (`navigation.md`) and the links debug
  builds take for tests (`test-links.md`).
- `linux/drafting/`: renders app screens to PNGs for design review; see its
  README. Unrelated to the Linux desktop runner beside it.
- `assets/`: images and static assets (declared in `pubspec.yaml`).
- `test/`: Dart tests (`*_test.dart`).
- Platform runners: `android/`, `ios/`, `web/`, `linux/`, `macos/`, `windows/`.

## Build, Test, and Development Commands
- Install deps: `flutter pub get`
- Run app (auto‑select device): `flutter run`
  - Web example: `flutter run -d chrome`
- Static analysis: `flutter analyze`
- Format code: `dart format .` (CI-friendly check: `dart format . --set-exit-if-changed`)
- Unit tests: `flutter test`
- Coverage (optional): `flutter test --coverage`
- Release builds: `flutter build apk` | `flutter build ios` | `flutter build web`

## Coding Style & Naming Conventions
- Dart/Flutter style, 2-space indent; prefer `final`/`const` and trailing commas.
- File names: `snake_case.dart`. Screens: `*_screen.dart`; services: `*_service.dart`.
- Types: `UpperCamelCase`; members/functions/vars: `lowerCamelCase`.
- Avoid `print`; use logs or comments when necessary.
- Lints: `flutter_lints` configured via `analysis_options.yaml`. Fix all `flutter analyze` issues before submitting.

## Code Structure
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
- Titles and labels are in sentence case and British English.

## Trips & MOTIS Compatibility
- Every journey the app shows or keeps as one trip (a search result, a saved trip, a plan, one stitched, caught or joined in the app) must be one the MOTIS backend accepts as an itinerary: every itinerary view has a working share link, which other MOTIS apps open through `/refresh-itinerary`.
- MOTIS refuses two street legs in a row (`invalid leg structure`), and reads two rides back to back as staying seated. A journey put together in the app is asked of the planner whole by `plannerItineraryId` / `JourneyGraphService.planWhole`, which joins stopovers at the stations and puts a walk between two rides; one with no id gets one at share time (`shareableId`).
- A journey joined at a change is shown or kept only as the planner planned it whole (`takePlanned`), so every change has its walk worked out and drawn; when the planner can't, it is left out and the rider told, never kept walkless. MOTIS does not check that a change can be made: it walks the rider across after the train has gone, so `everyChangeFits` does, by planned or live times.
- MOTIS takes the way to the first ride, or from the last, as one leg in its mode (`RENTAL`, `CAR_PARKING`), however many legs it answers with. It looks for any vehicle within the limit, and times out on a wide one: ask with the journey's own time and rental provider (`toRefreshParams(itinerary:)`), and keep the journey's own legs there.
- A new way to build or change a trip ships with a test that it gets an id, and is checked against Transitous before it is called done.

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

## Testing Guidelines
- Place tests in `test/` with `_test.dart` suffix (e.g., `route_field_box_test.dart`).
- Use `flutter_test`. Keep tests deterministic; mock location/permissions when needed.
- For API code, inject an `http.Client` into `TransitousClient` and drive it
  with `MockClient` from `package:http/testing.dart`. Parse tests should read
  the real captures in `test/fixtures/transitous/` rather than hand-written
  JSON; see the README there before re-capturing.
- Aim to cover core logic in `services/` and widget behaviors with golden or widget tests where practical.
- Always test: logic extracted to `lib/utils/`; two implementations merged into one; anything with an index, boundary or clock; the empty and degenerate cases.
- Pass the clock in (`DateTime? now`); never call `DateTime.now()` in a test.
- Seed old-version storage with literal key names, not `PrefsKeys`; constants move, released key names do not.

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
- The version name may go down; the versionCode never does (see Branches &
  Releases). `AppVersion` reads the package.
- Adding a key whose absence means its default needs no migration and no version bump; renaming, removing or reshaping stored data does.

## UI Changes & Screenshots
- Before adding, changing or removing an icon, read the rules on `UiIcons`
  (`lib/theme/ui_icons.dart`); icons come from there, never from `LucideIcons`.
- Any change the user can see gets screenshots of your work sent to the user: render them
  with `linux/drafting/`
- For bigger redesignd, send drafts before writing tests or wiring it up; the design usually moves once the user sees it.

## Branches & Releases
- `master` is the default branch; open PRs against it.
- `nightly` is updated from `master` by PR. Every push to it publishes a
  nightly release through the F-Droid repo (`blauertee/fdroid`) to phones
  that allow beta updates. Until the first stable release, all phones get it.
- A stable release is a nightly that proved itself, built again under its
  plain version (`v1.0.5-dev.41` → `v1.0.5`). It is a tag; there is no stable
  branch, so don't create one. Every phone gets it, nightly ones too.
- The owner releases stable: Actions → Nightly Build → Run workflow, on
  branch `nightly`, with the nightly's tag. Left empty, it builds a nightly.
- Without a direct request for that exact step, never:
  - push or merge to `master` or `nightly`; open a PR and leave merging to
    the owner;
  - run the Nightly Build workflow, or create, move or delete a `v*` tag or a
    GitHub release;
  - change the version in `pubspec.yaml`, except for the bump a storage
    change needs.
- Never delete or force-push `master` or `nightly`, and never open a PR
  *from* `nightly`: GitHub deletes a merged PR's branch.
- A stable version is released once. Before the next stable the version has to
  go up, even if storage didn't change; that bump needs no migration step.
- Don't fix a stable release from an older commit: nightly phones would
  install it as an update and run old code on newer storage. The fix goes
  through `master` and `nightly` like any change.
- The versionCode comes from `dev-build.yml`'s run number. Never rename that
  file, move a channel to another workflow, or change the formula in
  `build-release-apks.sh` so that a code could go down: phones would refuse
  every update after it.
- `update-fdroid-source.sh` writes files that `blauertee/fdroid` validates.
  Change their keys or paths there first.

### Changelogs
- Each stable release needs `changelogs/<version>.txt` on `nightly`, e.g.
  `changelogs/1.0.5.txt`; the release refuses to run without it. F-Droid shows
  it under "What's new", GitHub as the release notes.
- Plain text in English, at most 500 characters, one change per line
  starting with `• `. F-Droid renders no Markdown.
- Cover everything since the last stable release, not since the last nightly:
  `git log v1.0.5..<nightly tag>`.
- Write what a user notices, most important first. Leave out refactorings, CI,
  tests and bugs no stable release ever had.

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
- Never touch a locked worktree or one with changes, and don't work in the
  main checkout unless you were started there; it cannot be locked.
- Leave worktrees outside the main checkout's parent folder alone; the tool
  that made them manages them.

## Commit & Pull Request Guidelines
- Commits: concise, imperative subject (e.g., “Improve welcome transition”).
- Group related changes; keep diffs focused. Reference issues if applicable.
- PRs must include:
  - Clear description and rationale.
  - Test plan (commands run, devices/simulators tested).
  - Confirmation that `flutter analyze` passes and code is formatted.
- Run `flutter analyze`, `flutter test` and `dart format .` before each commit, not once at the end; analyze must be clean, not merely no-worse.

## Security & Configuration Tips
- Never put anything about the local dev setup or devices (machines, users,
  paths, hardware) into anything that reaches GitHub: commits, branches, PRs,
  issues, comments, CI config or logs.
- Never put real places from the user's own searches, saved places or
  location — coordinates, addresses, street or district names, stop names
  near them, or API captures of those queries — into anything that reaches
  GitHub. Fixtures and examples use public landmarks (Alexanderplatz,
  Hauptbahnhof) or invented data; re-capture a bug elsewhere before
  committing it.
- Do not commit secrets or keys. Manage platform permissions via `permission_handler` and update `AndroidManifest.xml`/`Info.plist` as needed.
- Keep `pubspec.yaml` assets in sync (e.g., `assets/images/welcome-image.png`).
