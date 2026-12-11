#!/usr/bin/env bash
# Lag App Store-skjermbilder i simulatorene App Store Connect krever.
#
# Bruk: ./screenshots.sh [mønster.stom ...]
#   Uten argumenter brukes de innebygde eksemplene i Stomacher/Examples/.
#   Tre skjermbilder per mønster per enhet (oversikt, med sidepanel, nærbilde), pluss hjelpesiden.
#   App Store tillater maks 10 per enhet; velg de beste.
#
# DEVICES="navn1;navn2" overstyrer enhetene (navn fra xcrun simctl list devices).
# Resultat: appstore/screenshots/<enhet>/NN-<navn>.jpg
set -euo pipefail
cd "$(dirname "$0")"

BUNDLE_ID=no.abrahamsen.stomacher
OUT=appstore/screenshots
# 13" iPad (2064 x 2752) og 6,9" iPhone (1320 x 2868) dekker alle størrelser; App Store skalerer ned.
IFS=';' read -r -a DEVICES <<< "${DEVICES:-iPad Pro 13-inch (M5);iPhone 18 Pro Max}"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

if [ $# -gt 0 ]; then PATTERNS=("$@"); else PATTERNS=(Stomacher/Examples/*.stom); fi
[ -f "${PATTERNS[0]}" ] || { echo "Fant ingen .stom-filer. Kjør ./lag_eksempler.py eller gi stier som argumenter."; exit 1; }

command -v xcodegen >/dev/null || { echo "Fant ikke xcodegen. Installer med: brew install xcodegen"; exit 1; }
xcodegen generate --quiet

step "Bygger for simulator"
xcodebuild -project Stomacher.xcodeproj -scheme Stomacher -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/sim -quiet build
APP=build/sim/Build/Products/Debug-iphonesimulator/Stomacher.app

for device in "${DEVICES[@]}"; do
  udid=$(xcrun simctl list devices available | grep -F "$device (" | grep -m1 -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}') \
    || { echo "Fant ikke simulatoren «$device». Hopper over."; continue; }
  dir="$OUT/$device"
  step "$device"
  rm -rf "$dir"; mkdir -p "$dir"

  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiBars 3 \
    --batteryState charged --batteryLevel 100 >/dev/null
  xcrun simctl uninstall "$udid" "$BUNDLE_ID" 2>/dev/null || true
  xcrun simctl install "$udid" "$APP"

  # Mønstrene kopieres inn i appens egen mappe, så appen kan lese dem.
  data=$(xcrun simctl get_app_container "$udid" "$BUNDLE_ID" data)
  mkdir -p "$data/tmp/screenshots"

  shoot() {  # shoot <filnavn> <launch-argumenter...>
    local name=$1; shift
    xcrun simctl terminate "$udid" "$BUNDLE_ID" 2>/dev/null || true
    xcrun simctl launch "$udid" "$BUNDLE_ID" -tourShown YES -AppleLanguages '(nb)' -AppleLocale nb_NO "$@" >/dev/null
    sleep 8   # la lerretet tegne ferdig
    # JPEG, fordi App Store avviser PNG med alfakanal (som simulatoren lager)
    xcrun simctl io "$udid" screenshot --type=jpeg "$dir/$name.jpg" >/dev/null 2>&1
    echo "  $dir/$name.jpg"
  }

  n=1
  for pattern in "${PATTERNS[@]}"; do
    base=$(basename "$pattern" .stom)
    file="$data/tmp/screenshots/$base.stom"
    cp "$pattern" "$file"
    # Tre utsnitt per mønster: oversikt, med sidepanel og nærbilde
    shoot "$(printf '%02d' $n)-$base-oversikt"  -screenshotFile "$file" -screenshotSidebar NO  -screenshotZoom 0.45; n=$((n + 1))
    shoot "$(printf '%02d' $n)-$base-panel"     -screenshotFile "$file" -screenshotSidebar YES -screenshotZoom 1;    n=$((n + 1))
    shoot "$(printf '%02d' $n)-$base-naerbilde" -screenshotFile "$file" -screenshotSidebar NO  -screenshotZoom 2.4;  n=$((n + 1))
  done
  shoot "$(printf '%02d' $n)-hjelp" -screenshotHelp YES

  xcrun simctl status_bar "$udid" clear
done

echo
echo "Ferdig. Skjermbildene ligger i $OUT/"
