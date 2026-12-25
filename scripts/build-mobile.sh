#!/usr/bin/env bash
# Build the phone apps for real devices into dist/ (git-ignored).
#
#   scripts/build-mobile.sh            # both
#   scripts/build-mobile.sh ios        # iPhone only
#   scripts/build-mobile.sh android    # Android only
#
# iPhone → dist/SiliconMode-ios-<version>-<build>.ipa
#   Release archive, exported with development signing (method "debugging", team LTBSK59BJ2,
#   automatic). It installs on the devices registered on the team; a new device needs to be
#   registered first (plug it in and run once from Xcode, or add it in the Developer site), then
#   re-run this script. Install: `xcrun devicectl device install app --device <udid> <ipa>`.
#
# Android → dist/SiliconMode-android-<version>.apk (+ .aab for Play)
#   Release build (R8), signed with the key whose variables are in
#   ~/.silicon-mode-secrets/android-release.env (override with SILICON_MODE_ANDROID_ENV).
#   Install: `adb install -r <apk>`. The debug APK is copied too (accepts adb-delivered sign-in links).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
WHAT="${1:-all}"
mkdir -p "$DIST"

build_ios() {
  local IOS="$ROOT/apps/ios" BUILD="$ROOT/apps/ios/build"
  local ARCHIVE="$BUILD/SiliconMode.xcarchive" EXPORT="$BUILD/export-dev" LOG="$BUILD/archive.log"
  cd "$IOS"
  xcodegen generate -q
  mkdir -p "$BUILD"
  rm -rf "$ARCHIVE" "$EXPORT"
  echo "iOS: archiving (log: $LOG)"
  if ! xcodebuild -project SiliconModeIOS.xcodeproj -scheme SiliconMode -configuration Release \
      -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" -derivedDataPath "$BUILD/dd-device" \
      -allowProvisioningUpdates archive >"$LOG" 2>&1; then
    grep -E "error:" "$LOG" | sort -u >&2 || tail -30 "$LOG" >&2
    exit 1
  fi
  local OPTS="$BUILD/ExportOptions-dev.plist"
  cat >"$OPTS" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>debugging</string>
  <key>teamID</key><string>LTBSK59BJ2</string>
  <key>signingStyle</key><string>automatic</string>
  <key>thinning</key><string>&lt;none&gt;</string>
</dict>
</plist>
PLIST
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$OPTS" -exportPath "$EXPORT" \
    -allowProvisioningUpdates >>"$LOG" 2>&1 || { tail -30 "$LOG" >&2; exit 1; }
  local PLIST="$ARCHIVE/Products/Applications/Silicon Mode.app/Info.plist"
  local VERSION BUILDNO OUT
  VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$PLIST")"
  BUILDNO="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$PLIST")"
  OUT="$DIST/SiliconMode-ios-$VERSION-$BUILDNO.ipa"
  cp "$EXPORT/Silicon Mode.ipa" "$OUT"
  echo "iOS: $OUT"
  echo "     installs on:"
  unzip -p "$OUT" "Payload/Silicon Mode.app/embedded.mobileprovision" | security cms -D \
    | plutil -extract ProvisionedDevices json -o - - | tr -d '[]"' | tr ',' '\n' | sed 's/^/       /'
  echo
}

build_android() {
  local AND="$ROOT/apps/android"
  local ENVFILE="${SILICON_MODE_ANDROID_ENV:-$HOME/.silicon-mode-secrets/android-release.env}"
  [[ -f "$ENVFILE" ]] || { echo "Android: no signing variables at $ENVFILE (see docs/ANDROID.md → Release)" >&2; exit 1; }
  # shellcheck disable=SC1090
  source "$ENVFILE"
  export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
  export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
  cd "$AND"
  echo "Android: building"
  ./gradlew -q testDebugUnitTest assembleDebug assembleRelease bundleRelease
  local VERSION
  VERSION="$(sed -nE 's/.*versionName = "([^"]+)".*/\1/p' app/build.gradle.kts | head -1)"
  cp app/build/outputs/apk/release/app-release.apk "$DIST/SiliconMode-android-$VERSION.apk"
  cp app/build/outputs/apk/debug/app-debug.apk "$DIST/SiliconMode-android-$VERSION-debug.apk"
  cp app/build/outputs/bundle/release/app-release.aab "$DIST/SiliconMode-android-$VERSION.aab"
  "$ANDROID_HOME/build-tools/$(ls "$ANDROID_HOME/build-tools" | sort -V | tail -1)/apksigner" verify \
    "$DIST/SiliconMode-android-$VERSION.apk"
  echo "Android: $DIST/SiliconMode-android-$VERSION.apk (+ -debug.apk, .aab)"
}

case "$WHAT" in
  ios) build_ios ;;
  android) build_android ;;
  all) build_ios; build_android ;;
  *) echo "usage: $0 [ios|android|all]" >&2; exit 2 ;;
esac

# The Mac release script owns SHA256SUMS; the phone builds get their own list.
cd "$DIST" && shasum -a 256 SiliconMode-ios-* SiliconMode-android-* 2>/dev/null > SHA256SUMS-mobile || true
