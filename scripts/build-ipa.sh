#!/usr/bin/env bash
# Builds an unsigned OdoLog .ipa you can sideload with Sideloadly, AltStore or TrollStore.
# Needs a Mac with Xcode (the version the project targets) and its command-line tools.
#
#   ./scripts/build-ipa.sh            → build/OdoLog-<version>-build<n>.ipa
#   ./scripts/build-ipa.sh ~/Desktop  → puts the .ipa there instead
#
# Sign-in and sync use your own Supabase project: copy Secrets.example.xcconfig to
# Secrets.xcconfig and fill it in first (see README ▸ Build your own IPA). Without it the
# app still builds and works on this phone only.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
OUT_DIR="${1:-$ROOT/build}"
WORK="$ROOT/build/ipa-work"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "xcodebuild not found. Install Xcode from the App Store, open it once, then run:" >&2
  echo "  sudo xcode-select -s /Applications/Xcode.app" >&2
  exit 1
fi

if [ ! -f Secrets.xcconfig ]; then
  echo "No Secrets.xcconfig: copying Secrets.example.xcconfig. Fill it in to enable sign-in and sync."
  cp Secrets.example.xcconfig Secrets.xcconfig
fi

rm -rf "$WORK"
mkdir -p "$WORK/Payload" "$OUT_DIR"

echo "Building OdoLog (Release, unsigned)… this takes a few minutes."
xcodebuild \
  -project OdoLog.xcodeproj \
  -scheme OdoLog \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$WORK/OdoLog.xcarchive" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  archive > "$WORK/build.log" 2>&1 || {
    echo "Build failed. Last lines of $WORK/build.log:" >&2
    grep -E "error:" "$WORK/build.log" | tail -20 >&2 || tail -30 "$WORK/build.log" >&2
    exit 1
  }

APP="$WORK/OdoLog.xcarchive/Products/Applications/OdoLog.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$APP/Info.plist")
IPA="$OUT_DIR/OdoLog-$VERSION-build$BUILD.ipa"

cp -R "$APP" "$WORK/Payload/"
(cd "$WORK" && rm -f app.ipa && zip -qry app.ipa Payload)
mv -f "$WORK/app.ipa" "$IPA"

echo "Done: $IPA"
echo "Sideload it with Sideloadly or AltStore (signs it with your Apple ID), or install with TrollStore."
