# Nuvio Companion

An iPhone app to choose what to watch and play it in [Nuvio](https://github.com/NuvioMedia/NuvioTV) on an Android TV.

- **Home:** what's up next, suggestions made from your history, and what's trending.
- **Search:** by name, by genre, or with a link from IMDb, Trakt, Simkl, TMDB or Letterboxd.
- **Library:** your Simkl history and lists.
- **Remote:** basic controls for the TV.

Not made by Nuvio or Simkl.

## Install

Sideload the unsigned IPA from [Releases](https://github.com/goon-123/nuvio-companion/releases). It needs iOS 17 or later.

## Two ways to play on the TV

| | Pairing | USB debugging |
|---|---|---|
| Set up | Enter a code once | Turn it on in the TV's Developer options |
| Opens | The title's page, then presses Play | The movie's or exact episode's streams |

Either way, playback starts by itself only when Nuvio is set to choose the first stream. That's under Playback in its settings: Stream selection in Essential mode, Auto Stream Selection in Advanced. With more than one Nuvio profile, turn on Remember Last Profile.

## Simkl

The app asks for a Client ID, which is free: make an app in [Simkl's developer settings](https://simkl.com/settings/developer/). The Client Secret isn't needed. The sign-in is kept in the iPhone's Keychain.

## Build

`scripts/generate.sh` makes the Xcode project. GitHub Actions runs the tests and builds the IPA on every push; pushing a `v*` tag publishes it.

See [THIRD-PARTY.md](THIRD-PARTY.md) for code from other projects.
