#!/bin/zsh
# Archives PinchDesk and uploads it to TestFlight.
#
# Needs ASC_KEY_ID and ASC_ISSUER_ID with a matching AuthKey_<id>.p8, an Apple
# Distribution certificate, and an App Store profile named "TailVNC App Store".
# Set SKIP_UPLOAD=1 to stop after signing.
#
# This signs with codesign rather than `xcodebuild -exportArchive`, which picks
# the certificate from whichever keychain is first and can stall on a prompt.
set -euo pipefail
cd "${0:A:h}/.."
: "${ASC_KEY_ID:?Set ASC_KEY_ID}" "${ASC_ISSUER_ID:?Set ASC_ISSUER_ID}"
key="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8}"
keychain="${SIGNING_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
build="${BUILD_DIR:-build/testflight}"
work="$build/ipa"
app="$work/Payload/PinchDesk.app"

profile=""
for candidate in "$HOME/Library/MobileDevice/Provisioning Profiles"/*.mobileprovision(N); do
  plist="$(security cms -D -i "$candidate" 2>/dev/null)" || continue
  if [[ "$(plutil -extract Name raw -o - - <<< "$plist")" == "TailVNC App Store" ]]; then
    profile="$candidate"
    break
  fi
done
[[ -n "$profile" ]] || { echo "No 'TailVNC App Store' profile installed" >&2; exit 1; }

xcodegen generate --quiet
xcodebuild -project PinchDesk.xcodeproj -scheme PinchDesk -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$build/PinchDesk.xcarchive" \
  -allowProvisioningUpdates -authenticationKeyPath "$key" \
  -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) APP_STORE' \
  -quiet archive

rm -rf "$work"
mkdir -p "$work/Payload"
ditto "$build/PinchDesk.xcarchive/Products/Applications/PinchDesk.app" "$app"
cp "$profile" "$app/embedded.mobileprovision"
security cms -D -i "$profile" | plutil -extract Entitlements xml1 -o "$build/entitlements.plist" -
# The profile allows a wildcard group; the app uses only its own default one.
plutil -remove keychain-access-groups "$build/entitlements.plist"

identity="$(security find-identity -v -p codesigning "$keychain" \
  | awk '/Apple Distribution/ { print $2; exit }')"
[[ -n "$identity" ]] || { echo "No Apple Distribution certificate in $keychain" >&2; exit 1; }
codesign -f --timestamp --generate-entitlement-der -s "$identity" --keychain "$keychain" \
  --entitlements "$build/entitlements.plist" "$app"
codesign --verify --strict --deep "$app"

version="$(plutil -extract CFBundleVersion raw "$app/Info.plist")"
ipa="${build:A}/PinchDesk-$version.ipa"
rm -f "$ipa"
(cd "$work" && zip -qry "$ipa" Payload)
echo "Signed $ipa"
[[ -z "${SKIP_UPLOAD:-}" ]] || exit 0
xcrun altool --upload-app -f "$ipa" -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
