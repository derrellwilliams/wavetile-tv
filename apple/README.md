# Wavetile TV for iPhone

The native app (SwiftUI, iOS 26.1+). The Apple TV app will join it here.

- `project.yml` makes the Xcode project: run `xcodegen generate --spec apple/project.yml` after adding files to `AppiOS/` or changing settings. The `.xcodeproj` is not committed.
- `Packages/WavetileTVKit` holds all the code: `DesignSystem`, `JellyfinKit` (sign-in, server checks), `VideoLibrary` (checked items, queries) and `Features` (screens).
- `node apple/scripts/icons.mjs` rebuilds the icon set from `Glyph.swift`. `npm run icons` draws the app icon.
- `python3 apple/scripts/grid-lint.py` flags literal sizes in `Features`.

`DesignSystem`, `JellyfinKit` and the app shell were copied from the Wavetile music app at commit `8675a4719d1d1742ee887436bb9d4879dd2f3c06`, then trimmed. Compare against that commit when bringing over later changes. Two marks are swapped on purpose: here the cube is the app icon and sits in Home's bar, and the wave is the pull to refresh.
