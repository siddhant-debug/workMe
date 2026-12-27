#!/bin/sh
# Pre-upload checks for the Recorder (decision 0005, rules in .claude/rules/recorder-release.md).
# Catches on this Mac what App Store Connect would reject after the upload.
#
#   Tests/preflight.sh                run checks, regenerate, archive, verify the archive, test-export. No upload.
#   Tests/preflight.sh --verify-only  only verify the existing build/Recorder.xcarchive
#   Tests/preflight.sh --upload       everything above, then upload (ONLY after the user said yes to this upload)
#
# Stops at the first problem and says what to fix.
set -e
cd "$(dirname "$0")/.."
MODE="${1:-check}"
ARCHIVE="${ARCHIVE:-build/Recorder.xcarchive}"   # the override is only for testing this script
APP="$ARCHIVE/Products/Applications/RecorderPhone.app"
WATCH="$APP/Watch/RecorderWatch.app"
LOG="uploaded-builds.txt"

fail() { echo "FAIL  $1"; echo; echo "Nothing was uploaded."; exit 1; }
ok() { echo "PASS  $1"; }
plist() { plutil -extract "$2" raw -o - "$1/Info.plist" 2>/dev/null || true; }

verify_archive() {
  [ -d "$APP" ] || fail "no archive at $ARCHIVE. Run without --verify-only first."
  [ -d "$WATCH" ] || fail "the watch app is not inside the phone app ($WATCH)."
  WANT="$(sed -n 's/^ *CURRENT_PROJECT_VERSION: *"\{0,1\}\([0-9]*\)"\{0,1\} *$/\1/p' project.yml | head -1)"
  [ -n "$WANT" ] || fail "cannot read CURRENT_PROJECT_VERSION from project.yml."

  # 1. Versions: phone, watch and project.yml agree.
  for A in "$APP" "$WATCH"; do
    GOT="$(plist "$A" CFBundleVersion)"
    [ "$GOT" = "$WANT" ] || fail "$(basename "$A") has build $GOT but project.yml says $WANT (Info.plist must use \$(CURRENT_PROJECT_VERSION))."
    [ -n "$(plist "$A" CFBundleShortVersionString)" ] || fail "$(basename "$A") has no CFBundleShortVersionString."
  done
  ok "build $WANT in the phone app, the watch app and project.yml"

  # 2. Keys every bundle must have. NSMotionUsageDescription is on BOTH apps on purpose (build 6 was rejected
  #    with 90683 on the phone app without it).
  for A in "$APP" "$WATCH"; do
    for KEY in NSMotionUsageDescription ITSAppUsesNonExemptEncryption CFBundleDisplayName; do
      [ -n "$(plist "$A" $KEY)" ] || fail "$(basename "$A") Info.plist has no $KEY (add it under 'info: properties' in project.yml)."
    done
  done
  for KEY in NSHealthShareUsageDescription NSHealthUpdateUsageDescription WKCompanionAppBundleIdentifier; do
    [ -n "$(plist "$WATCH" $KEY)" ] || fail "RecorderWatch.app Info.plist has no $KEY."
  done
  ok "required Info.plist keys are in both apps"

  # 3. Any privacy-sensitive framework a binary links or names needs its purpose string in that bundle.
  check_binary() {  # app-dir binary-name
    BIN="$1/$2"
    LINKED="$(otool -L "$BIN" | tr '\n' ' ') $(strings -a "$BIN" | grep -E '^(CM|HK)[A-Z][A-Za-z]+$' | tr '\n' ' ')"
    case "$LINKED" in *CoreMotion*|*" CM"*) [ -n "$(plist "$1" NSMotionUsageDescription)" ] || fail "$2 uses Core Motion but has no NSMotionUsageDescription.";; esac
    case "$LINKED" in *HealthKit*|*" HK"*) [ -n "$(plist "$1" NSHealthShareUsageDescription)" ] || fail "$2 uses HealthKit but has no NSHealthShareUsageDescription.";; esac
    # Only real system frameworks count; the Swift overlays (libswiftCoreLocation.dylib and similar) are linked by the toolchain.
    case "$LINKED" in */Frameworks/CoreLocation.framework*|*/Frameworks/CoreBluetooth.framework*|*/Frameworks/AVFoundation.framework*|*/Frameworks/Contacts.framework*|*/Frameworks/Photos.framework*|*/Frameworks/EventKit.framework*)
      fail "$2 links a privacy-sensitive framework this tool has never used. Add its purpose string and extend this check.";; esac
  }
  check_binary "$APP" RecorderPhone
  check_binary "$WATCH" RecorderWatch
  ok "every privacy-sensitive framework has its purpose string"

  # 4. Watch capabilities.
  ENT="$(codesign -d --entitlements - "$WATCH" 2>&1 || true)"
  case "$ENT" in *com.apple.developer.healthkit*) ok "watch app has the HealthKit entitlement";; *) fail "watch app is missing the HealthKit entitlement.";; esac
  BG="$(plutil -extract WKBackgroundModes xml1 -o - "$WATCH/Info.plist" 2>/dev/null || true)"
  case "$BG" in *workout-processing*) ok "watch app has the workout-processing background mode";; *) fail "watch app is missing WKBackgroundModes workout-processing (recording stops with the screen off).";; esac

  # 5. Icons and bundle ids.
  [ -f "$APP/Assets.car" ] && [ -f "$WATCH/Assets.car" ] || fail "an app has no Assets.car (app icon missing)."
  PHONE_ID="$(plist "$APP" CFBundleIdentifier)"; WATCH_ID="$(plist "$WATCH" CFBundleIdentifier)"
  [ "$(plist "$WATCH" WKCompanionAppBundleIdentifier)" = "$PHONE_ID" ] || fail "WKCompanionAppBundleIdentifier does not match the phone bundle id ($PHONE_ID)."
  case "$WATCH_ID" in "$PHONE_ID".*) ok "bundle ids match ($PHONE_ID, $WATCH_ID)";; *) fail "watch bundle id $WATCH_ID must start with $PHONE_ID.";; esac
}

if [ "$MODE" = "--verify-only" ]; then verify_archive; echo; echo "ALL PASSED (archive only; nothing built, nothing uploaded)"; exit 0; fi

echo "== 1. recorder checks"
sh Tests/run_checks.sh > "${TMPDIR:-/tmp}/recorder-preflight.txt" 2>&1 || { tail -20 "${TMPDIR:-/tmp}/recorder-preflight.txt"; fail "Tests/run_checks.sh failed."; }
ok "Tests/run_checks.sh"

echo "== 2. regenerate the project"
xcodegen generate > /dev/null || fail "xcodegen generate failed."
ok "xcodegen generate"

echo "== 3. build number is new"
WANT="$(sed -n 's/^ *CURRENT_PROJECT_VERSION: *"\{0,1\}\([0-9]*\)"\{0,1\} *$/\1/p' project.yml | head -1)"
LAST="$(sort -n "$LOG" 2>/dev/null | tail -1)"; LAST="${LAST:-0}"
[ "$WANT" -gt "$LAST" ] || fail "build $WANT was already used (last in $LOG: $LAST). Raise CURRENT_PROJECT_VERSION in project.yml. A rejected upload also burns its number."
ok "build $WANT is higher than the last one ($LAST)"

echo "== 4. archive (Release)"
rm -rf "$ARCHIVE" build/validate
xcodebuild -project Recorder.xcodeproj -scheme RecorderPhone -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" -allowProvisioningUpdates archive > "${TMPDIR:-/tmp}/recorder-archive.txt" 2>&1 \
  || { grep -E "error:" "${TMPDIR:-/tmp}/recorder-archive.txt" | head; fail "archive failed (full log: ${TMPDIR:-/tmp}/recorder-archive.txt)."; }
ok "archive"

echo "== 5. verify the archive"
verify_archive

echo "== 6. test export (signing and packaging, no upload)"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist ExportOptionsValidate.plist -exportPath build/validate \
  -allowProvisioningUpdates > "${TMPDIR:-/tmp}/recorder-export.txt" 2>&1 \
  || { grep -E "error:" "${TMPDIR:-/tmp}/recorder-export.txt" | head; fail "test export failed (full log: ${TMPDIR:-/tmp}/recorder-export.txt)."; }
ok "test export wrote build/validate/RecorderPhone.ipa"

if [ "$MODE" != "--upload" ]; then
  echo; echo "ALL PASSED. Build $WANT is ready. Nothing was uploaded. To upload (after the user says yes): Tests/preflight.sh --upload"
  exit 0
fi

echo "== 7. upload"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist ExportOptions.plist -exportPath build/export \
  -allowProvisioningUpdates > "${TMPDIR:-/tmp}/recorder-upload.txt" 2>&1 \
  || { tail -15 "${TMPDIR:-/tmp}/recorder-upload.txt"; fail "upload failed (full log: ${TMPDIR:-/tmp}/recorder-upload.txt)."; }
echo "$WANT" >> "$LOG"   # a rejected build still uses up its number: note it as rejected by hand if Apple refuses it
ok "uploaded build $WANT (recorded in $LOG)"
echo; echo "Wait for App Store Connect to finish processing (a few minutes) before installing from TestFlight."
