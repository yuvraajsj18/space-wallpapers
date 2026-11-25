#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if xcodebuild -version >/dev/null 2>&1; then
  swift test "$@"
else
  CLT_DIR="/Library/Developer/CommandLineTools/Library/Developer"
  swift test --disable-xctest \
    -Xswiftc -F -Xswiftc "$CLT_DIR/Frameworks" \
    -Xlinker -F -Xlinker "$CLT_DIR/Frameworks" \
    -Xlinker -rpath -Xlinker "$CLT_DIR/Frameworks" \
    -Xlinker -rpath -Xlinker "$CLT_DIR/usr/lib" \
    "$@"
fi
