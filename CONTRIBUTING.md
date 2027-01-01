# Contributing

Flare is Swift, AppKit and SwiftUI.

## Setup

macOS 26 and Xcode 26, or later.

```sh
swift test
scripts/build-app.sh debug
open build/Flare.app
```

Set `FLARE_SIGNING_IDENTITY` to a certificate name or SHA-1 hash to keep the Accessibility permission between builds. Otherwise the app is ad-hoc signed.

`scripts/release.sh` builds a signed, notarized DMG. It needs a Developer ID Application certificate and a `notarytool` keychain profile named `flare-notary`. Publishing the release updates the feed, which needs GitHub Pages with GitHub Actions as its source. `scripts/benchmark.sh` prints the memory and processor time of a running app.

## Guidelines

- Keep changes focused, and put them in the file that owns the behavior.
- Add a regression test when a bug can be reproduced deterministically.
- Never block or delay typing in other apps.
- Never lose what is on the clipboard.

Use conventional commit titles, for example `fix(typing): ignore times like 10:30`.

## Bug reports

Include the Flare and macOS versions, the app you were typing in, steps to reproduce, and expected and actual behavior. Leave out private text.

## License

Contributions are licensed under [GPLv3](LICENSE).
