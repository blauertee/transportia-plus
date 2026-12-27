# Transportia+

<p align="center">
  <img src="assets/branding/logo_rounded.png" width="120" alt="Transportia app icon" />
</p>

<p align="center">
  <b>Transportia+</b> is a fork of
  <a href="https://github.com/Wafler1/transportia">Wafler1/transportia</a>,
  like the original app this fork was mostly programmed by LLM assisted coding. This is mostly a personal project but if you like it feel free to use it and make suggestions.
</p>

---

## What this fork adds

- **Saved trips** — keep an itinerary for later, with live times refreshed.
- **A richer search** — pick exact transport modes, via stops, transfers,
  walking/cycling speed and step-free routes right from the search screen.
- **A redesigned journey view** — one continuous timeline from search to
  itinerary, with tappable stops and pull-to-refresh.
- **Side-by-side install** — its own app ID, so it runs next to the original.

## Preview 

<p align="center">
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/1.png" width="45%" alt="Search with the bike to the station" />
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/2.png" width="45%" alt="Search results: train only or coach" />
</p>
<p align="center">
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/3.png" width="45%" alt="Graph of the ways on after missing a change" />
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/4.png" width="45%" alt="Trip timeline with changes" />
</p>
<p align="center">
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/5.png" width="45%" alt="Routed walk between two stops on the map" />
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/6.png" width="45%" alt="Bike leg on the map" />
</p>
<p align="center">
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/7.png" width="45%" alt="Place search for nearby shops" />
</p>

## Install
A release on GooglePlay is not planned.

Add the F-Droid repo: **https://blauertee.github.io/fdroid/**

### Stable
What F-Droid installs by default. Until the first stable release is out, that
is the newest nightly.

### Nightly
Open Transportia+ in F-Droid and turn on *Allow beta updates* in its menu.
Turning it off again keeps the installed nightly until a newer stable release
comes out.



## What Transportia offers

- **Plan routes with confidence**
  - compare step‑by‑step options
  - see transfers and timing at a glance
- **Understand what’s moving**
  - live map of nearby stops
  - vehicles visible on the map
- **Check stop times fast**
  - upcoming arrivals and departures for any stop
- **Keep essentials handy**
  - save home, work, and favourites
  - start a trip with one tap
- **Stay focused**
  - intentionally simple UI for quick navigation

## The original app

The upstream app (not this fork) is also available on Google Play and
IzzyOnDroid:

<p align="left">
  <a href="https://play.google.com/store/apps/details?id=one.wafler.transportia">
    <img src="https://play.google.com/intl/en_us/badges/images/generic/en_badge_web_generic.png" alt="Get it on Google Play" height="60" />
  </a>
</p>

[<img src="https://gitlab.com/IzzyOnDroid/repo/-/raw/master/assets/IzzyOnDroidButtonGreyBorder_nofont.png" height="50" alt="Get it at IzzyOnDroid">](https://apt.izzysoft.de/packages/one.wafler.transportia)

## Suggestions, issues, or bugs

Feel free to leave suggestions or report bugs.

When reporting a bug, include:
- device + OS version
- steps to reproduce
- expected vs actual behavior
- screenshots or screen recordings if possible

**[Issue Tracker](https://github.com/blauertee/transportia-plus/issues/new/choose)**

## Contributing

Contributions are welcome! It'd be nice not to work on this alone. A few
things that make maintaining this a lot easier:

**Open an issue before you build.** With LLM assisted coding, adding features
has become VERY simple, so writing the code isn't the difficult part anymore.
Agreeing on what the app should be is. Before you pour a lot of work into
something, open an issue and describe what you're planning and why. Tell me
the use case, not just the feature. That way we can discuss it first, and you
don't end up with a big PR that I have to push back on. Otherwise you can always
just maintain your own fork.

**Keep PRs small.** One feature or fix per PR. If a PR does five things and we
agree on three of them, I can't just merge those three. Small PRs get reviewed
and merged fast; big ones get stuck on whichever part we disagree on.

**Where I want the app to go.** I want to keep it focused and minimal: a MOTIS
client that supports the complete feature set of the API while offering
maximal usability. Customization in the settings is a good thing where a
compromise that fits most people can't be reached, but an app that doesn't
need users to go into the settings at all is always superior. So the solution
to not agreeing on needed features isn't always an off toggle in the
settings.

**The practical bits:**
- Open PRs against `master`. `master` is merged into `nightly` from time to
  time, and every change on `nightly` publishes a nightly release on the
  F-Droid repo. A nightly that holds up becomes the next stable release.
- Run `flutter analyze`, `flutter test` and `dart format .` before pushing.
- Add screenshots for anything the user can see.
- If you code with an agent, point it at [AGENTS.md](AGENTS.md); it has the
  repo's conventions.

## Thanks to

<a href="https://transitous.org/">Transitous</a> - Free and open public transport routing.

<a href="https://maplibre.org/">MapLibre GL</a> - Interactive vector tile maps in the browser.

<a href="https://lucide.dev/">Lucide</a> - Beautiful & consistent icon toolkit made by the community.
