# Stackyard iOS reference

A SwiftUI app with native iOS 27 controls and fake data. It is a reference for the Stackyard web UI. It has no network access and no real data.

## Build

Run the Build workflow by hand from the Actions tab or with `gh workflow run build.yml -f output=ipa`.

- `ipa`: an unsigned IPA, for install with Sideloadly.
- `screenshots`: Light and Dark screenshots from an iPhone 14 Pro simulator.

Each run uses macOS minutes. Do not add a push trigger.
