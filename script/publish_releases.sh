#!/usr/bin/env bash
set -euo pipefail

MODE="${1:---local}"
VERSION="${2:-1.0.0}"
NOTES="${3:-Bug fixes and improvements.}"
BUCKET="spacewall-releases"
ORIGIN="https://spacewall.app"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RELEASES_DIR="$ROOT_DIR/dist/releases"
SITE_DIR="$ROOT_DIR/site"
WRANGLER="$SITE_DIR/node_modules/.bin/wrangler"

if [[ "$MODE" != "--local" && "$MODE" != "--remote" ]]; then
  echo "usage: $0 [--local|--remote] [version] [release-notes]" >&2
  exit 2
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
CHECKSUMS_FILE="$WORK_DIR/checksums.json"
TAURI_MANIFEST="$WORK_DIR/latest.json"
APPCAST_FILE="$WORK_DIR/appcast.xml"
printf '{}' > "$CHECKSUMS_FILE"

put_object() {
  local key="$1"
  local file="$2"
  local content_type="$3"
  local disposition="${4:-}"

  if [[ "$MODE" == "--remote" ]]; then
    cf r2 objects put "$key" \
      --bucket-name "$BUCKET" \
      --file "$file" \
      --content-type "$content_type"
  else
    (
      cd "$SITE_DIR"
      if [[ -n "$disposition" ]]; then
        "$WRANGLER" r2 object put "${BUCKET}/${key}" \
          --local \
          --file "$file" \
          --content-type "$content_type" \
          --content-disposition "$disposition"
      else
        "$WRANGLER" r2 object put "${BUCKET}/${key}" \
          --local \
          --file "$file" \
          --content-type "$content_type"
      fi
    )
  fi
}

upload_if_exists() {
  local id="$1"
  local filename="$2"
  local content_type="$3"
  local file="$RELEASES_DIR/$filename"
  if [[ ! -f "$file" ]]; then
    echo "skip: $filename (not in $RELEASES_DIR)"
    return
  fi

  local sha
  sha="$(shasum -a 256 "$file" | awk '{print $1}')"
  local key="v${VERSION}/${filename}"

  echo "uploading ($MODE): $key ($sha)"
  put_object "$key" "$file" "$content_type" "attachment; filename=\"${filename}\""

  node -e '
    const fs = require("fs");
    const path = process.argv[1];
    const data = JSON.parse(fs.readFileSync(path, "utf8"));
    data[process.argv[2]] = process.argv[3];
    fs.writeFileSync(path, JSON.stringify(data, null, 2));
  ' "$CHECKSUMS_FILE" "$id" "$sha"
}

upload_if_exists "macos" "SpaceWall-${VERSION}-macOS-arm64.dmg" "application/x-apple-diskimage"
upload_if_exists "windows-exe" "SpaceWall-${VERSION}-Windows-x64-setup.exe" "application/vnd.microsoft.portable-executable"
upload_if_exists "windows-msi" "SpaceWall-${VERSION}-Windows-x64.msi" "application/x-msi"
upload_if_exists "linux-deb" "SpaceWall-${VERSION}-Linux-amd64.deb" "application/vnd.debian.binary-package"
upload_if_exists "linux-appimage" "SpaceWall-${VERSION}-Linux-x86_64.AppImage" "application/octet-stream"

echo "uploading ($MODE): v${VERSION}/checksums.json"
put_object "v${VERSION}/checksums.json" "$CHECKSUMS_FILE" "application/json; charset=utf-8"

# --- Sparkle 2 macOS Auto-Update Feed (updater/appcast.xml) ---
MAC_ZIP="$RELEASES_DIR/SpaceWall-${VERSION}-macOS-arm64.zip"
MAC_SIG_FILE="${MAC_ZIP}.ed25519"
if [[ -f "$MAC_ZIP" && -f "$MAC_SIG_FILE" ]]; then
  MAC_ZIP_KEY="updater/v${VERSION}/SpaceWall-${VERSION}-macOS-arm64.zip"
  echo "uploading ($MODE): $MAC_ZIP_KEY"
  put_object "$MAC_ZIP_KEY" "$MAC_ZIP" "application/zip"

  MAC_SIG="$(tr -d '\r\n' < "$MAC_SIG_FILE")"
  MAC_LEN="$(stat -f%z "$MAC_ZIP")"
  PUB_DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"

  cat >"$APPCAST_FILE" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Space Wall</title>
    <link>${ORIGIN}</link>
    <description>Wallpapers shipped from Hubble Telescope</description>
    <language>en</language>
    <item>
      <title>Space Wall ${VERSION}</title>
      <pubDate>${PUB_DATE}</pubDate>
      <sparkle:version>${VERSION}</sparkle:version>
      <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description><![CDATA[<p>${NOTES}</p>]]></description>
      <enclosure
        url="${ORIGIN}/download/updater/v${VERSION}/SpaceWall-${VERSION}-macOS-arm64.zip"
        length="${MAC_LEN}"
        type="application/octet-stream"
        sparkle:edSignature="${MAC_SIG}" />
    </item>
  </channel>
</rss>
XML

  echo "uploading ($MODE): updater/appcast.xml"
  put_object "updater/appcast.xml" "$APPCAST_FILE" "application/xml; charset=utf-8"
fi

# --- Tauri v2 Windows & Linux Auto-Update Manifest (updater/latest.json) ---
node -e '
  const fs = require("fs");
  const path = require("path");
  const dir = process.argv[1];
  const version = process.argv[2];
  const notes = process.argv[3];
  const origin = process.argv[4];
  const outPath = process.argv[5];

  const platforms = {};
  const winSig = path.join(dir, `SpaceWall-${version}-Windows-x64-setup.exe.sig`);
  if (fs.existsSync(winSig)) {
    platforms["windows-x86_64"] = {
      url: `${origin}/download/windows-exe`,
      signature: fs.readFileSync(winSig, "utf8").trim(),
    };
  }
  const linuxSig = path.join(dir, `SpaceWall-${version}-Linux-x86_64.AppImage.sig`);
  if (fs.existsSync(linuxSig)) {
    platforms["linux-x86_64"] = {
      url: `${origin}/download/linux-appimage`,
      signature: fs.readFileSync(linuxSig, "utf8").trim(),
    };
  }

  if (Object.keys(platforms).length > 0) {
    const manifest = {
      version,
      notes,
      pub_date: new Date().toISOString(),
      platforms,
    };
    fs.writeFileSync(outPath, JSON.stringify(manifest, null, 2));
  }
' "$RELEASES_DIR" "$VERSION" "$NOTES" "$ORIGIN" "$TAURI_MANIFEST"

if [[ -f "$TAURI_MANIFEST" ]]; then
  echo "uploading ($MODE): updater/latest.json"
  put_object "updater/latest.json" "$TAURI_MANIFEST" "application/json; charset=utf-8"
fi
