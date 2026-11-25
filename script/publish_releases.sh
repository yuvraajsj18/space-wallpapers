#!/usr/bin/env bash
set -euo pipefail

MODE="${1:---local}"
VERSION="${2:-1.0.0}"
BUCKET="spacewall-releases"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RELEASES_DIR="$ROOT_DIR/dist/releases"
SITE_DIR="$ROOT_DIR/site"
WRANGLER="$SITE_DIR/node_modules/.bin/wrangler"

if [[ "$MODE" != "--local" && "$MODE" != "--remote" ]]; then
  echo "usage: $0 [--local|--remote] [version]" >&2
  exit 2
fi

CHECKSUMS_FILE="$(mktemp)"
trap 'rm -f "$CHECKSUMS_FILE"' EXIT
printf '{}' > "$CHECKSUMS_FILE"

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
  (
    cd "$SITE_DIR"
    "$WRANGLER" r2 object put "${BUCKET}/${key}" \
      "$MODE" \
      --file "$file" \
      --content-type "$content_type" \
      --content-disposition "attachment; filename=\"${filename}\""
  )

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
(
  cd "$SITE_DIR"
  "$WRANGLER" r2 object put "${BUCKET}/v${VERSION}/checksums.json" \
    "$MODE" \
    --file "$CHECKSUMS_FILE" \
    --content-type "application/json; charset=utf-8"
)
