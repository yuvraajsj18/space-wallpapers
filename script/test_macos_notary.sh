#!/usr/bin/env bash
# Exercise release selection without reading a real keychain or contacting Apple.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export PATH="$tmp:$PATH"
export TEST_KEYCHAIN="$tmp/login keychain-db" TEST_LOG="$tmp/log"
export SPARKLE_SIGN_UPDATE="$tmp/sign_update"
unset CODESIGN_IDENTITY NOTARY_PROFILE NOTARY_KEYCHAIN NOTARY_TEAM_ID
touch "$TEST_KEYCHAIN"
cat > "$tmp/security" <<'STUB'
#!/bin/bash
case "$1" in
  login-keychain) printf '    "%s"\n' "$TEST_KEYCHAIN" ;;
  find-identity) echo '  1) ABC123 "Developer ID Application: Test (24M75S6Y5A)"' ;;
  *) exit 1 ;;
esac
STUB
cat > "$tmp/xcrun" <<'STUB'
#!/bin/bash
set -eu
[[ "$1" == notarytool ]]
printf '%s\n' "$*" >> "$TEST_LOG"
case "$2" in
  store-credentials)
    [[ "$3" == SpaceWallNotary && "$4" == --keychain && "$5" == "$TEST_KEYCHAIN" ]]
    [[ "$6" == --apple-id && "$7" == dev@example.com && "$8" == --team-id && "$9" == 24M75S6Y5A ]]
    [[ "${10}" == --validate && $# == 10 ]] ;;
  history)
    [[ "$3" == --keychain-profile && "$4" == SpaceWallNotary ]]
    case "${SCENARIO:-login}" in
      login) [[ "$5" == --keychain && "$6" == "$TEST_KEYCHAIN" ]] ;;
      offline) echo 'Could not contact Apple' >&2; exit 69 ;;
      legacy|missing) if [[ "$SCENARIO" == legacy && "$5" == --output-format ]]; then exit 0; fi
        echo 'No Keychain password item found for profile: SpaceWallNotary' >&2; exit 69 ;;
    esac ;;
  submit)
    [[ "$4" == --keychain-profile && "$5" == SpaceWallNotary ]]
    [[ "$6" == --keychain && "$7" == "$TEST_KEYCHAIN" && "$8" == --wait ]] ;;
  *) exit 1 ;;
esac
STUB
cat > "$tmp/generate_keys" <<'STUB'
#!/bin/bash
[[ "$1" == -p ]] && echo 'xwTHmgxgYoSI5zYMdpG0tnAnGVXdaJIt5mx0KDCmGd4='
STUB
printf '#!/bin/bash\nexit 1\n' > "$tmp/sign_update"
printf '#!/bin/bash\ntouch "$TEST_LOG.build"\nexit 1\n' > "$tmp/swift"
chmod +x "$tmp"/{security,xcrun,generate_keys,sign_update,swift}

package="$root/script/package_macos.sh"
"$package" --setup-notary <<< dev@example.com
"$package" --check
CODESIGN_IDENTITY='Developer ID Application: Test (24M75S6Y5A)' "$package" --check
SCENARIO=legacy "$package" --check
if SCENARIO=missing "$package" --release 1.3.0 >"$tmp/error" 2>&1; then exit 1; fi
grep -q -- '--setup-notary' "$tmp/error"
if SCENARIO=offline "$package" --release 1.3.0 >"$tmp/error" 2>&1; then exit 1; fi
grep -q 'Could not contact Apple' "$tmp/error"
if grep -q -- '--setup-notary' "$tmp/error"; then exit 1; fi
if SCENARIO=legacy NOTARY_KEYCHAIN="$TEST_KEYCHAIN" "$package" --check 2>/dev/null; then exit 1; fi
if CODESIGN_IDENTITY=- "$package" --release 1.3.0 2>/dev/null; then exit 1; fi
[[ ! -f "$TEST_LOG.build" ]]

source "$root/script/macos_notary.sh"
check_notary
submit_notary "test app.zip"
submit_notary "test installer.dmg"
[[ "$(grep -c 'notarytool submit' "$TEST_LOG")" == 2 ]]
echo "Mac notarization checks passed."
