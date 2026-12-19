#!/bin/bash
# Archives BigScreen (tvOS) and verifies the build as it will be signed for the App Store.
# Uploads nothing. Usage: archive-bigscreen.sh [archive path]
#
# The archive is built unsigned because a signed one needs a development profile, which Apple only
# issues to teams with a registered Apple TV. The export signs for distribution, which needs no device.
set -euo pipefail
cd "$(dirname "$0")/../.."

TEAM=UYT5K989XD
BUNDLE_ID=com.marcduerst.solarlens-bigscreen
ARCHIVE_PATH="${1:-$HOME/Library/Developer/Xcode/Archives/$(date '+%Y-%m-%d')/Solar Lens BigScreen $(date '+%d-%m-%Y, %H.%M').xcarchive}"
WORK=$(mktemp -d)
die() { echo "STOP: $* (logs: $WORK)" >&2; exit 1; }

xcodebuild -project SolarLens.xcodeproj -scheme "Solar Lens BigScreen" -configuration Release \
  -destination 'generic/platform=tvOS' -archivePath "$ARCHIVE_PATH" \
  CODE_SIGNING_ALLOWED=NO archive > "$WORK/archive.log" 2>&1 \
  || { grep "error:" "$WORK/archive.log" | sort -u >&2; die "archive failed"; }

# The export takes the entitlements from the existing signature. Without this ad-hoc one the app
# would silently lose iCloud and the keychain group that holds the login.
APP="$ARCHIVE_PATH/Products/Applications/Solar Lens BigScreen.app"
ENTITLEMENTS="$WORK/entitlements.plist"
sed "s/\$(AppIdentifierPrefix)/$TEAM./g" "Solar Lens BigScreen/Solar Lens BigScreen.entitlements" > "$ENTITLEMENTS"
plutil -insert application-identifier -string "$TEAM.$BUNDLE_ID" "$ENTITLEMENTS"
plutil -insert 'com\.apple\.developer\.team-identifier' -string "$TEAM" "$ENTITLEMENTS"
if grep -q '\$(' "$ENTITLEMENTS"; then die "unresolved variable in the entitlements"; fi
for framework in "$APP"/Frameworks/*; do
  if [ -e "$framework" ]; then codesign -f -s - "$framework"; fi
done
codesign -f -s - --entitlements "$ENTITLEMENTS" --generate-entitlement-der "$APP"

sed 's/<string>upload</<string>export</' ExportOptions-release.plist > "$WORK/export.plist"
xcodebuild -exportArchive -archivePath "$ARCHIVE_PATH" -exportOptionsPlist "$WORK/export.plist" \
  -exportPath "$WORK/export" -allowProvisioningUpdates > "$WORK/export.log" 2>&1 \
  || { tail -20 "$WORK/export.log" >&2; die "export failed"; }
unzip -q "$WORK"/export/*.ipa -d "$WORK/ipa"
SIGNED="$WORK/ipa/Payload/Solar Lens BigScreen.app"
codesign --verify --deep --strict "$SIGNED" || die "invalid signature"
codesign -d --entitlements - --xml "$SIGNED" 2>/dev/null > "$WORK/signed.plist"

python3 - "$SIGNED/Info.plist" "$WORK/signed.plist" "$ENTITLEMENTS" <<'PY' || die "verification failed, do not upload"
import plistlib, re, sys

info, signed, expected = (plistlib.load(open(path, "rb")) for path in sys.argv[1:4])
project = open("SolarLens.xcodeproj/project.pbxproj").read()
version = set(re.findall(r"MARKETING_VERSION = ([\d.]+);", project))
build = set(re.findall(r"CURRENT_PROJECT_VERSION = (\d+);", project))

checks = {
    "version": {info["CFBundleShortVersionString"]} == version,
    "build number": {info["CFBundleVersion"]} == build,
    "distribution signature": signed.get("get-task-allow") is False,
    "iCloud production": signed.get("com.apple.developer.icloud-container-environment") == "Production",
}
for key, value in expected.items():
    # The export switches pushes from development to production.
    checks[key] = signed.get(key) == ("production" if key == "aps-environment" else value)

for name, ok in checks.items():
    print("OK " if ok else "BAD", name)
print("Version", info["CFBundleShortVersionString"], "build", info["CFBundleVersion"])
sys.exit(not all(checks.values()))
PY

rm -rf "$WORK"
echo "ARCHIVE_PATH=$ARCHIVE_PATH"
