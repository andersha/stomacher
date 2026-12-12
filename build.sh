#!/usr/bin/env bash
# Bygg Stomacher fra terminalen.
#
# Bruk: ./build.sh          sjekk-bygg for iOS uten signering (ingen simulator trengs)
#       ./build.sh sim      bygg, installer og start appen i simulatoren
#       ./build.sh test     kjør enhetstestene (StomacherTests) i iPad-simulatoren
#
# SIM_DEVICE=<UDID> velger simulator (xcrun simctl list devices); standard er første tilgjengelige iPad.
set -euo pipefail
cd "$(dirname "$0")"

PROJECT=Stomacher.xcodeproj
SCHEME=Stomacher
BUNDLE_ID=no.abrahamsen.stomacher
OUT=build

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

# project.yml er kilden til prosjektoppsettet, så Xcode-prosjektet genereres alltid på nytt.
command -v xcodegen >/dev/null || { echo "Fant ikke xcodegen. Installer med: brew install xcodegen"; exit 1; }
step "Genererer Xcode-prosjekt fra project.yml"
xcodegen generate --quiet

case "${1:-check}" in
  check)
    step "Bygger for generisk iOS (uten signering)"
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
      -destination 'generic/platform=iOS' -derivedDataPath "$OUT/check" \
      CODE_SIGNING_ALLOWED=NO -quiet build
    echo "Bygget OK."
    ;;
  sim)
    # UDID, siden simulatornavn kan inneholde parenteser, f.eks. «iPad mini (A20 Pro)»
    SIM_DEVICE="${SIM_DEVICE:-$(xcrun simctl list devices available | grep -m1 'iPad' | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}')}"
    [ -n "$SIM_DEVICE" ] || { echo "Fant ingen iPad-simulator. Sett SIM_DEVICE."; exit 1; }
    step "Bygger og starter i simulator: $SIM_DEVICE"
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
      -destination "platform=iOS Simulator,id=$SIM_DEVICE" \
      -derivedDataPath "$OUT/sim" -quiet build
    xcrun simctl boot "$SIM_DEVICE" 2>/dev/null || true
    # Xcode 27 erstattet Simulator.app med Device Hub; åpne den som finnes
    open -a Simulator 2>/dev/null || open -b com.apple.dt.Devices 2>/dev/null || true
    xcrun simctl install "$SIM_DEVICE" "$OUT/sim/Build/Products/Debug-iphonesimulator/Stomacher.app"
    xcrun simctl launch "$SIM_DEVICE" "$BUNDLE_ID"
    sleep 10   # første oppstart etter installasjon er treg
    xcrun simctl io "$SIM_DEVICE" screenshot "$OUT/simulator.png" >/dev/null
    echo "Skjermbilde: $OUT/simulator.png"
    ;;
  test)
    SIM_DEVICE="${SIM_DEVICE:-$(xcrun simctl list devices available | grep -m1 'iPad' | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}')}"
    [ -n "$SIM_DEVICE" ] || { echo "Fant ingen iPad-simulator. Sett SIM_DEVICE."; exit 1; }
    step "Kjører enhetstester i simulator: $SIM_DEVICE"
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
      -destination "platform=iOS Simulator,id=$SIM_DEVICE" \
      -derivedDataPath "$OUT/test" -quiet test
    echo "Testene besto."
    ;;
  *)
    echo "Ukjent valg: $1 (bruk: ./build.sh [check|sim|test])"; exit 1
    ;;
esac
