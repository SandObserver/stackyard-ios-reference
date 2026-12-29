# Stackyard iOS reference

A SwiftUI app with native iOS 27 controls and fake data. It is a reference for the Stackyard web UI. It has no network access and no real data.

## Build

Run the Build workflow by hand from the Actions tab or with `gh workflow run build.yml -f output=ipa`.

- `ipa`: an unsigned IPA, for install with Sideloadly.
- `test`: unit tests, then the accessibility audit and screenshots of every screen on an iPhone 14 Pro simulator.
- `test-all-looks`: the same audit and screenshots in Light, Dark, the largest text size and right to left. Takes about four times as long.
- `capture`: records one capture scene on the chosen iPhone or iPad simulator, with the `scene`, `orientation`, `appearance` and `device` inputs. The artifact holds the video, `marks.txt` with the time of each step, and the test log.

Each run uses macOS minutes. Do not add a push trigger.
