#!/bin/bash
# Archive a signed Release build for the App Store. Add --upload to send it to App Store Connect.
# Run this in Terminal on the Mac itself, not over SSH: signing needs the unlocked login keychain.
set -euo pipefail
cd "$(dirname "$0")/.."
upload=false
case "${1:-}" in
  '') ;;
  --upload) upload=true ;;
  *) echo 'Usage: scripts/archive.sh [--upload]' >&2; exit 2 ;;
esac

settings=$(xcodebuild -project Zoneborough.xcodeproj -target Zoneborough -configuration Release \
  -showBuildSettings 2>/dev/null)
setting() { awk -F ' = ' -v key="$1" '{ gsub(/^ +/, "", $1) } $1 == key { print $2; exit }' <<< "$settings"; }
version=$(setting MARKETING_VERSION)
build=$(setting CURRENT_PROJECT_VERSION)
team=$(setting DEVELOPMENT_TEAM)
if [[ " $(setting SWIFT_ACTIVE_COMPILATION_CONDITIONS) " =~ (DEBUG|ZONEBOROUGH_DEV) ]]; then
  echo 'Release has developer flags set. Remove them before archiving.' >&2
  exit 1
fi

# Xcode's Organizer lists archives in dated folders here.
archive="$HOME/Library/Developer/Xcode/Archives/$(date +%F)/Zoneborough-$version-$build.xcarchive"
if [[ -e "$archive" ]]; then
  echo "Already archived: $archive" >&2
  echo 'Raise CURRENT_PROJECT_VERSION in the project and project.yml, or move that archive.' >&2
  exit 1
fi
xcodebuild -quiet archive -project Zoneborough.xcodeproj -scheme Zoneborough -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" -allowProvisioningUpdates
codesign --verify --deep --strict "$archive/Products/Applications/Zoneborough.app"
echo "Archived $version ($build): $archive"
$upload || { echo 'Open Xcode > Window > Organizer to validate and distribute it.'; exit 0; }

work=$(mktemp -d "${TMPDIR:-/tmp}/zoneborough.XXXXXX")
trap 'rm -rf "$work"' EXIT
cat > "$work/options.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$team</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/export" \
  -exportOptionsPlist "$work/options.plist" -allowProvisioningUpdates
echo "Uploaded $version ($build). It appears in TestFlight after Apple processes it."
