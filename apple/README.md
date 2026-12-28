# Wavetile TV for iPhone and Apple TV

The native apps (SwiftUI, iOS 26.1+ and tvOS 26.1+), from one package. Schemes `WavetileTV-iOS` and `WavetileTV-tvOS`; both are internal TestFlight only.

- `project.yml` makes the Xcode project: run `xcodegen generate --spec apple/project.yml` after adding files to `AppiOS/`, `ApptvOS/` or `UITests/`, or changing settings. The `.xcodeproj` is not committed.
- `Packages/WavetileTVKit` holds all the code: `DesignSystem`, `JellyfinKit` (sign-in, server checks), `VideoLibrary` (checked items, queries), `VideoPlayback` (device profile, plans, reports), `VideoDownloads` (iPhone only in practice) and `Features` (models and screens). iPhone screens sit behind `#if os(iOS)`; Apple TV screens are in `Features/TV/` behind `#if os(tvOS)`.
- `UITests/` holds the navigation tests for both apps (Siri Remote presses on Apple TV).
- `node apple/scripts/icons.mjs` rebuilds the icon set from `Glyph.swift`. `npm run icons` draws the app icon.
- `python3 apple/scripts/grid-lint.py` flags literal sizes in `Features`.

`DesignSystem`, `JellyfinKit` and the app shell were copied from the Wavetile music app at commit `8675a4719d1d1742ee887436bb9d4879dd2f3c06`, then trimmed. Compare against that commit when bringing over later changes. Two marks are swapped on purpose: here the cube is the app icon and sits in Home's bar, and the wave is the pull to refresh.
