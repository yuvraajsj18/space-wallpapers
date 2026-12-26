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

### Mac releases

Run these commands from any checkout on the release Mac. Replace `1.3.0` with the release version.

```bash
./script/package_macos.sh --check
./script/package_macos.sh --release 1.3.0
```

The check selects the team’s Developer ID Application identity, checks the Sparkle public key, and asks Apple to verify access. It looks for `SpaceWallNotary` in the login keychain first. If the profile is missing there, it tries the default search used by earlier releases. Set `NOTARY_KEYCHAIN` to select a specific keychain without fallback. Use `NOTARY_PROFILE` for a different profile or `CODESIGN_IDENTITY` to choose between multiple valid certificates.

If the profile is missing, run `./script/package_macos.sh --setup-notary` once under the macOS account that ships the app. Enter the Apple Developer email and an [app-specific password](https://support.apple.com/en-us/102654) at the prompts. Apple validates the credentials before saving them in Keychain. Run `--check` from a fresh shell to confirm access. For a network error, retry the check when Apple is reachable.

The release command repeats the check, signs and notarizes the app and disk image, and verifies the Sparkle signature. It moves finished files into `dist/releases/` after the checks pass. The plain version argument alone is for local packaging. It skips notarization unless `NOTARY_PROFILE` is set.

Run `./script/test_macos_notary.sh` to test the release checks with simulated credentials.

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

Branch and pull request builds produce unsigned installers. To build them locally, run `cargo tauri build --config tauri.ci.json` from `desktop/src-tauri`.

To sign updates, push a release tag such as `v1.5.0` or run the workflow on that tag. Store `TAURI_SIGNING_PRIVATE_KEY` in the GitHub `release` environment and restrict that environment to tags matching `v*`.

## License

The Space Wallpapers source code uses the [MIT License](LICENSE). Hubble photographs and other third-party materials retain their own licenses and credit requirements. See the [ESA/Hubble image usage terms](https://esahubble.org/copyright/).
