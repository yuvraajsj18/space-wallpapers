## Space Wall Mac releases

- Run `./script/package_macos.sh --check` to verify Developer ID, Sparkle, and Apple notarization before a release.
- Use `./script/package_macos.sh --release VERSION` for distribution. It selects the signing identity for the Space Wall team and reuses the `SpaceWallNotary` profile across checkouts.
- If both keychain searches report a missing profile, use `./script/package_macos.sh --setup-notary` once on the release Mac. Use the private credential prompt for new credentials. Keep passwords out of chat, command arguments, source files, and logs.
- Keep the current Mac download and Sparkle feed live until both the app and DMG pass notarization. See [Mac releases](README.md#mac-releases).
