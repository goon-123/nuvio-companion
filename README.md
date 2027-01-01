# Nuvio Companion

An iPhone app to choose what to watch and play it in [Nuvio](https://github.com/NuvioMedia/NuvioTV) on an Android TV.

- **Home:** what to go on with, the top 10 movies and shows today or this week, what's in theaters, and suggestions made from your history.
- **Explore:** by name, by category, or with a link from IMDb, Trakt, Simkl, TMDB or Letterboxd.
- **Calendar:** new episodes of your shows, and when movies open. Reminders for movies, in theaters or at home.
- **Library:** your Simkl lists. Mark a whole show, a season or single episodes, and rate them.
- Trailers play in the app.
- **Remote:** basic controls for the TV.

Not made by Nuvio or Simkl.

## Install

Sideload the unsigned IPA from [Releases](https://github.com/goon-123/nuvio-companion/releases). It needs iOS 17 or later.

For updates in Feather, AltStore or SideStore, add this source:

```
https://github.com/goon-123/nuvio-companion/releases/latest/download/apps.json
```

## Two ways to play on the TV

| | Pairing | USB debugging |
|---|---|---|
| Set up | Enter a code once | Turn it on in the TV's Developer options |
| Opens | The title's page, then presses Play | The movie's or exact episode's streams |

Either way, playback starts by itself only when Nuvio is set to choose the first stream. That's under Playback in its settings: Stream selection in Essential mode, Auto Stream Selection in Advanced. With more than one Nuvio profile, turn on Remember Last Profile.

## Simkl

The app asks for a Client ID, which is free: make an app in [Simkl's developer settings](https://simkl.com/settings/developer/). When it asks for the kind, choose "TV, devices & command line". The Client Secret isn't needed. The sign-in is kept in the iPhone's Keychain.

For the same library on the TV, set Library Source and Watch Progress to Simkl in Nuvio's Settings, under Tracking, Sources.

## Build

`scripts/generate.sh` makes the Xcode project. GitHub Actions runs the tests and builds the IPA on every push; pushing a `v*` tag publishes it.

See [THIRD-PARTY.md](THIRD-PARTY.md) for code from other projects.
