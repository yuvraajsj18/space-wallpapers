# Sourced by package_macos.sh. Keep the account and password in Keychain.
NOTARY_TEAM_ID="${NOTARY_TEAM_ID:-24M75S6Y5A}"
NOTARY_PROFILE="${NOTARY_PROFILE:-SpaceWallNotary}"

login_keychain() {
  if [[ -n "${NOTARY_KEYCHAIN:-}" ]]; then
    printf '%s\n' "$NOTARY_KEYCHAIN"
  else
    security login-keychain | sed -E 's/^[[:space:]]*"//; s/"$//'
  fi
}

setup_notary() {
  local account path
  path="$(login_keychain)"
  [[ -f "$path" ]] || { echo "Cannot find the login keychain at $path" >&2; return 1; }
  read -r -p "Apple Developer email: " account
  [[ -n "$account" ]] || { echo "An Apple Developer email is required." >&2; return 1; }
  # Let notarytool prompt securely. Never put the password in argv or the environment.
  xcrun notarytool store-credentials "$NOTARY_PROFILE" --keychain "$path" \
    --apple-id "$account" --team-id "$NOTARY_TEAM_ID" --validate
}

check_notary() {
  local path error
  path="$(login_keychain)"
  NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE" --keychain "$path")
  if error="$(xcrun notarytool history "${NOTARY_ARGS[@]}" --output-format json 2>&1 >/dev/null)"; then
    echo "Verified $NOTARY_PROFILE in $path."
    return 0
  fi

  # Previous releases used Apple's default search without an explicit keychain.
  if [[ -z "${NOTARY_KEYCHAIN:-}" && "$error" == *"No Keychain password item found"* ]]; then
    NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
    if error="$(xcrun notarytool history "${NOTARY_ARGS[@]}" --output-format json 2>&1 >/dev/null)"; then
      echo "Verified $NOTARY_PROFILE using Apple's default keychain search."
      return 0
    fi
  fi
  printf '%s\n' "$error" >&2
  if [[ "$error" == *"No Keychain password item found"* ]]; then
    echo "Restore $NOTARY_PROFILE once with ./script/package_macos.sh --setup-notary" >&2
  fi
  return 1
}

submit_notary() {
  xcrun notarytool submit "$1" "${NOTARY_ARGS[@]}" --wait
}

check_release() {
  local identities key_tool
  identities="$(security find-identity -v -p codesigning | awk -v team="($NOTARY_TEAM_ID)" \
    '/"Developer ID Application: / && index($0, team) {print}')"
  if [[ -z "${CODESIGN_IDENTITY:-}" ]]; then
    if [[ -z "$identities" || "$identities" == *$'\n'* ]]; then
      echo "Select one valid Developer ID Application identity for team $NOTARY_TEAM_ID with CODESIGN_IDENTITY." >&2
      return 1
    fi
    SIGN_ID="$(awk '{print $2}' <<< "$identities")"
  elif ! awk -v id="$SIGN_ID" '
    $2 == id { found=1 }
    { sub(/^[^"]*"/, ""); sub(/"$/, ""); if ($0 == id) found=1 }
    END { exit !found }
  ' <<< "$identities"; then
    echo "CODESIGN_IDENTITY must match a Developer ID Application identity for team $NOTARY_TEAM_ID." >&2
    return 1
  fi

  key_tool="$(dirname "$SIGN_UPDATE_BIN")/generate_keys"
  if [[ ! -x "$SIGN_UPDATE_BIN" || ! -x "$key_tool" || "$("$key_tool" -p)" != "$SPARKLE_PUBLIC_ED_KEY" ]]; then
    echo "Check the Sparkle signing tools and the Space Wall update key in Keychain." >&2
    return 1
  fi
  echo "Verified Developer ID and Sparkle signing key."
  check_notary
}
