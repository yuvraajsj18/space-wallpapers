<img src="assets/icon.png" width="64" height="64" alt="Space Wallpapers icon">

# Space Wallpapers

A minimal desktop app that sets real high-resolution Hubble Space Telescope photographs from the official ESA/Hubble wallpaper archive as your desktop wallpaper — available natively for **macOS** (SwiftUI/AppKit) and cross-platform for **Windows & Linux** (Tauri v2 / Rust).

## Features

- Streams full-resolution Hubble nebulae, galaxies, star clusters, and deep-field photographs directly from ESA/Hubble's official wallpaper archive (no API key required).
- Verifies `Type: Observation` and pure Hubble attribution, ranks candidates by usable pixel resolution for your display aspect ratio, and validates full image bitstream integrity before applying.
- Simple scheduling: Manual, 15 minutes, 30 minutes, 1 hour, 6 hours, or Daily.
- Apply to all displays or the primary display, plus automatic macOS Spaces synchronization.
- Quiet menu bar / system tray companion so wallpaper rotation continues in the background after closing the window.
- Share the current wallpaper or a favorite. macOS shares the full-resolution file. Windows and Linux share the ESA/Hubble photo page or copy its link when system sharing is unavailable.
- **Post on X** opens an editable draft with a link to the selected photo on Space Wall. Visitors can download the app or share the photo again. The website uses the `wallpaper` campaign tag to measure visits from X and records `x_post_clicked` when someone opens a draft on the site. It cannot tell whether they publish.
- Adaptive light and dark theme matching the Ceisium warm copper/parchment/obsidian palette.

## macOS (Native Swift App)

Build and run:

```bash
./script/build_and_run.sh
```

Run tests (works with both full Xcode and Command Line Tools–only macOS installations):

```bash
./script/test.sh
```

## Windows & Linux (Tauri v2 App in `desktop/`)

Run Rust tests:

```bash
cd desktop/src-tauri && cargo test
```

Run locally in development (or build native `.msi`/`.exe` on Windows and `.deb`/`.AppImage` on Linux):

```bash
cd desktop/src-tauri
cargo run          # run directly
cargo tauri build  # package installers
```

Native Windows and Linux installers are also built automatically by [`.github/workflows/release-desktop.yml`](.github/workflows/release-desktop.yml).
