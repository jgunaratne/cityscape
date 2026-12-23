#!/bin/bash
# Run from a Mac with Xcode selected. Never installs, signs, or uploads a build.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodebuild >/dev/null || ! command -v xcrun >/dev/null; then
  echo 'Use a Mac with Xcode and an iOS Simulator SDK installed.' >&2
  exit 2
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/zoneborough.XXXXXX")
trap 'rm -rf "$work"' EXIT
plutil -lint Zoneborough/Resources/Info.plist Zoneborough/Resources/PrivacyInfo.xcprivacy
cmp Generated/atlas.json Zoneborough/Resources/GameAssets/atlas.json
xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library Zoneborough/Shared/*.swift \
  Zoneborough/Models/CityBackupDocument.swift Zoneborough/Services/SaveStore.swift \
  Tests/SaveRecoveryChecks.swift -o "$work/recovery"
"$work/recovery"
for variant in player developer; do
  flags=()
  configuration=Release
  conditions=''
  if [[ $variant == developer ]]; then
    flags=(-D DEBUG -D ZONEBOROUGH_DEV)
    configuration=Debug
    conditions='DEBUG ZONEBOROUGH_DEV'
  fi
  echo "Checking $variant rules and layouts..."
  xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library ${flags[@]+"${flags[@]}"} \
    Zoneborough/Shared/*.swift Zoneborough/UI/CityViewport.swift Tests/ZoneboroughChecks.swift \
    -o "$work/checks"
  "$work/checks"
  echo "Building $configuration for Simulator..."
  xcodebuild -quiet -project Zoneborough.xcodeproj -scheme Zoneborough \
    -configuration "$configuration" -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$work/build" CODE_SIGNING_ALLOWED=NO \
    SWIFT_ACTIVE_COMPILATION_CONDITIONS="$conditions" build
  app="$work/build/Build/Products/$configuration-iphonesimulator/Zoneborough.app"
  test "$(plutil -extract CFBundleDisplayName raw "$app/Info.plist")" = Zoneborough
  test -f "$app/PrivacyInfo.xcprivacy"
  test -f "$app/GameAssets/atlas.json"
done
echo 'Both simulator builds and rule checks passed. Run the on-device playtest separately.'
