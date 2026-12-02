# DockPalette

A native macOS launcher palette. Hold **Option + Command** and move the pointer to bring up a grid of your Dock and installed apps, then click an icon to launch it.

DockPalette is a menu bar app written in Swift (AppKit + SwiftUI). It keeps everything local and has no external dependencies. The interface is currently in Simplified Chinese.

## Features

- **Flexible activation.** Option + Command plus pointer movement is the default. You can also use the Control + Option preset or record your own shortcut paired with a mouse action. An extra button, such as a mouse side button or F1–F20, can toggle the palette. The palette stays open until you click an icon; release-to-open is optional.
- **DOCK tab.** Pinned apps are on top, imported from the system Dock on first launch. Running apps that aren't pinned are below. The list can follow the Dock or be maintained on its own.
- **APP tab.** All installed apps, from Launchpad and the application folders. New installs appear automatically, or you can keep your own list.
- **Custom tabs.** Create your own app groups, and reorder, hide or recolor any tab.
- **Search.** Type to filter the current tab or all tabs, then press Return to open the result.
- **Fast navigation.** Turn pages by dragging, with two-finger swipes or from the keyboard. Switch tabs with ⌘1…, Control + Tab or Control + scroll.
- **Layout and placement.** Rows, columns, icon size and spacing are all adjustable, and the palette can appear near the pointer, centered or on a specific screen.
- **Appearance.** Set the theme color and the running-dot color and size. You can also show an optional Dock icon and have the palette switch to an English input source while it's open.
- **Safe by design.** The system Dock is only ever read, never modified. Configuration stays on this Mac, with no account or network service.

See the [feature reference](docs/FEATURES.md) for how each feature and setting behaves.

> If you also run another gesture launcher (such as Charmstone), give the two tools different key combinations so they don't open at the same time.

## Build and run

Requires macOS 13+ and a Swift 6.0+ toolchain (Xcode or Command Line Tools).

```sh
./scripts/build.sh
open ~/Library/Caches/DockPalette/DockPalette.app
```

- The script builds an ad-hoc-signed app for this Mac; it isn't notarized. The output goes to `~/Library/Caches/DockPalette`, and you can override that with `DOCKPALETTE_BUILD_DIR`. Don't put it on a synced drive (such as Synology Drive under `~/Library/CloudStorage`), because the file attributes added there make `codesign` fail.
- Each build refreshes a Finder alias to the build folder inside the project folder. To install, drag `DockPalette.app` from there to Applications.
- Mouse-click and side-button activation need the Accessibility permission. An ad-hoc signature changes with every build, so macOS forgets that permission. To keep it, sign with a stable certificate:

  ```sh
  SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/build.sh
  ```

- DockPalette keeps running after you close Settings. Quit it from its menu bar menu.

Run the tests (using the `swift` folder inside `DOCKPALETTE_BUILD_DIR` if you set it):

```sh
swift test --scratch-path ~/Library/Caches/DockPalette/swift
```

## Configuration

- Settings are saved in `~/Library/Application Support/DockPalette/state.json`.
- `DOCKPALETTE_DATA_DIR` points a test copy at a separate configuration folder. Launching with `--show` opens the palette directly.
- Dock import and sync only read `persistent-apps` from `com.apple.dock`. If a read fails, the existing list is kept.

## Documentation

- [Feature reference](docs/FEATURES.md): detailed behavior of every feature and setting.
- [Version 1 scope](docs/V1.md): interaction decisions, exclusions and technical choices.
- [Module extensions](docs/MODULES.md): how tabs are registered and how new modules would be added.
- [Validation log](docs/VALIDATION.md): checks run for each release.

## Source layout

- `Sources/DockPaletteCore`: app model, configuration, Dock parsing, palette layout and the gesture state machine.
- `Sources/DockPalette`: the AppKit and SwiftUI app, covering the menu bar, palette, Settings, shortcuts and app launching.
- `Tests`: core and app-level tests. The configuration and Dock sync tests use only temporary folders and a simulated Dock.
- `Resources`: app bundle information.
- `scripts`: packaging and icon generation.

## License

[MIT](LICENSE)
