#!/usr/bin/env bash
set -euo pipefail

APP_NAME="SpaceWallpapers"
DISPLAY_NAME="Space Wall"
BUNDLE_ID="com.yuvraj.SpaceWallpapers"
MIN_SYSTEM_VERSION="14.0"
SPARKLE_FEED_URL="https://spacewall.app/appcast.xml"
SPARKLE_PUBLIC_ED_KEY="xwTHmgxgYoSI5zYMdpG0tnAnGVXdaJIt5mx0KDCmGd4="

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
RELEASES_DIR="$DIST_DIR/releases"
ICON_PNG="$ROOT_DIR/assets/icon.png"
DMG_BG_TIFF="$ROOT_DIR/assets/dmg-background.tiff"

SIGN_ID="${CODESIGN_IDENTITY:--}"
SIGN_UPDATE_BIN="${SPARKLE_SIGN_UPDATE:-$HOME/.config/spacewall/sparkle-2.10.1/bin/sign_update}"
MODE="${1:-}"
if [[ "$MODE" == --* || -n "${NOTARY_PROFILE:-}" ]]; then
  source "$ROOT_DIR/script/macos_notary.sh"
  case "$MODE" in
    --setup-notary) setup_notary; check_notary; exit 0 ;;
    --check) check_release; exit 0 ;;
    --release) shift ;;
    --*) echo "Usage: $0 --check | --setup-notary | --release VERSION" >&2; exit 2 ;;
  esac
  if [[ $# != 1 || ! "$1" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]]; then
    echo "Specify a release version, for example --release 1.3.0" >&2
    exit 2
  fi
  check_release
fi

VERSION="${1:-1.0.0}"
ARCH="$(uname -m)"
DMG_NAME="SpaceWall-${VERSION}-macOS-${ARCH}.dmg"
ZIP_NAME="SpaceWall-${VERSION}-macOS-${ARCH}.zip"

if [[ ! -f "$ICON_PNG" ]]; then
  echo "error: missing required icon asset at $ICON_PNG" >&2
  exit 1
fi

cd "$ROOT_DIR"
echo "Building $DISPLAY_NAME ($VERSION) release binary for $ARCH..."
swift build -c release
BUILD_DIR="$(swift build -c release --show-bin-path)"
BUILD_BINARY="$BUILD_DIR/$APP_NAME"

WORK_DIR="$(mktemp -d)"
MOUNT_POINT=""
cleanup() {
  if [[ -n "$MOUNT_POINT" && -d "$MOUNT_POINT" ]]; then
    hdiutil detach "$MOUNT_POINT" -quiet -force >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

# Keep incomplete packages out of the directory used by publish_releases.sh.
DMG_PATH="$WORK_DIR/$DMG_NAME"
ZIP_PATH="$WORK_DIR/$ZIP_NAME"

APP_BUNDLE="$WORK_DIR/$DISPLAY_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_FRAMEWORKS="$APP_CONTENTS/Frameworks"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_BINARY="$APP_MACOS/$APP_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"
ICON_ICNS="$APP_RESOURCES/AppIcon.icns"

mkdir -p "$APP_MACOS" "$APP_FRAMEWORKS" "$APP_RESOURCES" "$RELEASES_DIR"
cp "$BUILD_BINARY" "$APP_BINARY"
chmod +x "$APP_BINARY"

# Embed Sparkle.framework cleanly inside Contents/Frameworks and set rpath
SPARKLE_FW="$BUILD_DIR/Sparkle.framework"
if [[ ! -d "$SPARKLE_FW" ]]; then
  SPARKLE_FW="$(find "$ROOT_DIR/.build" -maxdepth 6 -type d -name "Sparkle.framework" -path "*macos*" | head -n 1 || true)"
fi
if [[ -z "$SPARKLE_FW" || ! -d "$SPARKLE_FW" ]]; then
  echo "error: could not locate built Sparkle.framework in .build" >&2
  exit 1
fi
cp -R "$SPARKLE_FW" "$APP_FRAMEWORKS/Sparkle.framework"
if ! otool -l "$APP_BINARY" | grep -q "@executable_path/../Frameworks"; then
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP_BINARY"
fi

ICONSET_DIR="$WORK_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
sips -z 16 16     "$ICON_PNG" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
sips -z 32 32     "$ICON_PNG" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
sips -z 32 32     "$ICON_PNG" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
sips -z 64 64     "$ICON_PNG" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
sips -z 128 128   "$ICON_PNG" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
sips -z 256 256   "$ICON_PNG" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "$ICON_PNG" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
sips -z 512 512   "$ICON_PNG" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "$ICON_PNG" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
sips -z 1024 1024 "$ICON_PNG" --out "$ICONSET_DIR/icon_512x512@2x.png" >/dev/null
iconutil -c icns "$ICONSET_DIR" -o "$ICON_ICNS"

cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleName</key>
  <string>$DISPLAY_NAME</string>
  <key>CFBundleDisplayName</key>
  <string>$DISPLAY_NAME</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>$VERSION</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>SUFeedURL</key>
  <string>$SPARKLE_FEED_URL</string>
  <key>SUPublicEDKey</key>
  <string>$SPARKLE_PUBLIC_ED_KEY</string>
  <key>SUEnableAutomaticChecks</key>
  <true/>
  <key>SUScheduledCheckInterval</key>
  <integer>21600</integer>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>$BUNDLE_ID</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>spacewall</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
PLIST

SIGN_ARGS=(--force --sign "$SIGN_ID")
if [[ "$SIGN_ID" != "-" ]]; then
  SIGN_ARGS+=(--options runtime --timestamp)
fi

# Sign Sparkle's nested helpers inside-out before signing Space Wall.app (required for Hardened Runtime & notarization)
SPARKLE_EMBEDDED="$APP_FRAMEWORKS/Sparkle.framework"
for nested in \
  "$SPARKLE_EMBEDDED/Versions/B/XPCServices/Installer.xpc" \
  "$SPARKLE_EMBEDDED/Versions/B/XPCServices/Downloader.xpc" \
  "$SPARKLE_EMBEDDED/Versions/B/Autoupdate" \
  "$SPARKLE_EMBEDDED/Versions/B/Updater.app" \
  "$SPARKLE_EMBEDDED"; do
  if [[ -e "$nested" ]]; then
    codesign "${SIGN_ARGS[@]}" "$nested"
  fi
done
codesign "${SIGN_ARGS[@]}" "$APP_BUNDLE"
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  echo "Submitting $DISPLAY_NAME.app for Apple notarization (profile: $NOTARY_PROFILE)..."
  NOTARY_APP_ZIP="$WORK_DIR/notary-app.zip"
  ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$NOTARY_APP_ZIP"
  submit_notary "$NOTARY_APP_ZIP"
  xcrun stapler staple "$APP_BUNDLE"
  xcrun stapler validate "$APP_BUNDLE"
  rm -f "$NOTARY_APP_ZIP"
fi

# Create Sparkle auto-update archive (.zip) from signed (and stapled) app bundle and sign with EdDSA key
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"
if [[ -x "$SIGN_UPDATE_BIN" ]]; then
  "$SIGN_UPDATE_BIN" -p "$ZIP_PATH" > "$ZIP_PATH.ed25519"
  "$SIGN_UPDATE_BIN" --verify "$ZIP_PATH" "$(cat "$ZIP_PATH.ed25519")"
  echo "Verified Sparkle update signature for $ZIP_NAME."
fi

# Detach any existing mounted "Space Wall" volume so volume name is clean
if [[ -d "/Volumes/$DISPLAY_NAME" ]]; then
  hdiutil detach "/Volumes/$DISPLAY_NAME" -quiet -force >/dev/null 2>&1 || true
fi

DMG_STAGE="$WORK_DIR/dmg-stage"
mkdir -p "$DMG_STAGE"
cp -R "$APP_BUNDLE" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"

if [[ -f "$DMG_BG_TIFF" ]]; then
  mkdir -p "$DMG_STAGE/.background"
  cp "$DMG_BG_TIFF" "$DMG_STAGE/.background/background.tiff"
fi

# Branded volume icon
cp "$ICON_ICNS" "$DMG_STAGE/.VolumeIcon.icns"

RW_DMG="$WORK_DIR/temp-rw.dmg"
hdiutil create \
  -srcfolder "$DMG_STAGE" \
  -volname "$DISPLAY_NAME" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -size 60m \
  "$RW_DMG" >/dev/null

ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
MOUNT_POINT="$(echo "$ATTACH_OUT" | awk -F'\t' '/\/Volumes\//{print $3}' | head -n 1)"
if [[ -z "$MOUNT_POINT" || ! -d "$MOUNT_POINT" ]]; then
  echo "error: failed to mount temporary read-write DMG" >&2
  exit 1
fi

# Set custom volume icon flag & hide .background folder
if command -v SetFile >/dev/null 2>&1; then
  SetFile -a C "$MOUNT_POINT" || true
  [[ -d "$MOUNT_POINT/.background" ]] && SetFile -a V "$MOUNT_POINT/.background" || true
fi

# Configure Finder window layout (.DS_Store)
if [[ -f "$MOUNT_POINT/.background/background.tiff" ]]; then
  osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$DISPLAY_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {220, 140, 880, 568}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 108
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.tiff"
    set position of item "$DISPLAY_NAME.app" of container window to {185, 266}
    set position of item "Applications" of container window to {475, 266}
    update without registering applications
    delay 2
    close
    open
    delay 1
    close
  end tell
end tell
APPLESCRIPT
fi

chmod -Rf go-w "$MOUNT_POINT" >/dev/null 2>&1 || true
sync
hdiutil detach "$MOUNT_POINT" -quiet
MOUNT_POINT=""

hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH" >/dev/null

if [[ "$SIGN_ID" != "-" ]]; then
  codesign --force --sign "$SIGN_ID" --timestamp "$DMG_PATH"
  codesign --verify --verbose=2 "$DMG_PATH"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "Submitting $DMG_NAME for Apple notarization (profile: $NOTARY_PROFILE)..."
    submit_notary "$DMG_PATH"
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler validate "$DMG_PATH"
    spctl -a -t open --context context:primary-signature -vv "$DMG_PATH"
  fi
fi

mv "$DMG_PATH" "$ZIP_PATH" "$RELEASES_DIR/"
if [[ -f "$ZIP_PATH.ed25519" ]]; then
  mv "$ZIP_PATH.ed25519" "$RELEASES_DIR/"
else
  rm -f "$RELEASES_DIR/$ZIP_NAME.ed25519"
fi
DMG_PATH="$RELEASES_DIR/$DMG_NAME"
shasum -a 256 "$DMG_PATH" > "$DMG_PATH.sha256"
echo "Packaged: $DMG_PATH ($(du -h "$DMG_PATH" | awk '{print $1}'))"
cat "$DMG_PATH.sha256"
