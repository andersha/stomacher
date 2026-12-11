#!/usr/bin/env bash
# Bygg, sjekk i simulatoren, arkiver og last opp Stomacher til TestFlight.
#
# Bruk: ./release.sh [ny-versjon]      f.eks. ./release.sh 0.3.0
#   Uten versjon brukes MARKETING_VERSION fra project.yml.
#
# Steg: simulator (du bekrefter) -> arkiv -> opplasting til App Store Connect (du bekrefter).
# Bygget havner i TestFlight. Ingenting sendes til App Store-gjennomgang eller publiseres.
#
# Trenger release.env (se release.env.example) med en App Store Connect API-nøkkel.
# SKIP_SIM=1 hopper over simulatoren. SKIP_UPLOAD=1 stopper etter at .ipa er laget.
set -euo pipefail
cd "$(dirname "$0")"

[ -f release.env ] && { set -a; source release.env; set +a; }

PROJECT=Stomacher.xcodeproj
SCHEME=Stomacher
OUT=build

step()    { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
confirm() { read -r -p "$1 [j/N] " a; [[ "$a" =~ ^[jJyY] ]]; }

if [ -n "$(git status --porcelain)" ]; then
  git status --short
  confirm "Du har ulagrede endringer i git. Fortsette likevel?" || exit 1
fi

if [ -n "${1:-}" ]; then
  sed -i '' "s/MARKETING_VERSION: \"[^\"]*\"/MARKETING_VERSION: \"$1\"/" project.yml
fi
VERSION=$(grep -m1 -o 'MARKETING_VERSION: "[^"]*"' project.yml | cut -d'"' -f2)
BUILD_NUMBER=$(date +%Y%m%d%H%M)   # må øke for hver opplasting; et tidsstempel gjør alltid det
echo "Versjon $VERSION (bygg $BUILD_NUMBER), commit $(git rev-parse --short HEAD)"

if [ -z "${SKIP_UPLOAD:-}" ]; then
  for v in ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH; do
    [ -n "${!v:-}" ] || { echo "Mangler $v i release.env (se release.env.example)"; exit 1; }
  done
  [ -f "$ASC_KEY_PATH" ] || { echo "ASC_KEY_PATH peker ikke på en fil: $ASC_KEY_PATH"; exit 1; }
fi

if [ -z "${SKIP_SIM:-}" ]; then
  ./build.sh sim
  open "$OUT/simulator.png"
  confirm "Ser appen riktig ut i simulatoren?" || { echo "Stoppet."; exit 1; }
else
  command -v xcodegen >/dev/null || { echo "Fant ikke xcodegen. Installer med: brew install xcodegen"; exit 1; }
  xcodegen generate --quiet
fi

# Signering bruker Apple-kontoen som er logget inn i Xcode.
step "Arkiverer release-bygg"
rm -rf "$OUT/Stomacher.xcarchive" "$OUT/ipa"
xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$OUT/Stomacher.xcarchive" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" -allowProvisioningUpdates -quiet archive

if [ -n "${SKIP_UPLOAD:-}" ]; then
  step "Eksporterer .ipa"
  xcodebuild -exportArchive -archivePath "$OUT/Stomacher.xcarchive" -exportPath "$OUT/ipa" \
    -exportOptionsPlist ExportOptions.plist -allowProvisioningUpdates -quiet
  echo "Laget $(ls "$OUT"/ipa/*.ipa)"
  exit 0
fi

confirm "Laste opp $VERSION ($BUILD_NUMBER) til TestFlight?" || { echo "Stoppet før opplasting."; exit 0; }

# Samme eksportinnstillinger, men med destination=upload, så xcodebuild laster opp selv.
step "Laster opp til App Store Connect (TestFlight)"
cp ExportOptions.plist "$OUT/ExportOptions-upload.plist"
plutil -replace destination -string upload "$OUT/ExportOptions-upload.plist"
xcodebuild -exportArchive -archivePath "$OUT/Stomacher.xcarchive" -exportPath "$OUT/upload" \
  -exportOptionsPlist "$OUT/ExportOptions-upload.plist" -allowProvisioningUpdates \
  -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" -quiet
echo "Ferdig. Bygg $BUILD_NUMBER behandles nå i App Store Connect og dukker opp i TestFlight om noen minutter."
