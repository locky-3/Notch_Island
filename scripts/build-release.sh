#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
version="${1:-}"
output="${2:-$root/build/release}"

if [[ $# -lt 1 || $# -gt 2 || ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Usage: $0 VERSION [OUTPUT_DIRECTORY]" >&2
    exit 2
fi

cd "$root"
command -v xcodegen >/dev/null
xcodebuild -version
mkdir -p "$output"
output="$(cd "$output" && pwd)"

if [[ -e "$output/NotchIsland.app" || -e "$output/NotchIsland.xcarchive" ]]; then
    echo "Output already exists in $output. Choose a fresh output directory." >&2
    exit 1
fi

staging="$(mktemp -d "$output/.archive.XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT
archive="$staging/NotchIsland.xcarchive"

xcodegen generate
xcodebuild -scheme NotchIsland -configuration Release -destination 'generic/platform=macOS' \
    -archivePath "$archive" -derivedDataPath "$staging/DerivedData" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- \
    "MARKETING_VERSION=$version" archive

archived_app="$archive/Products/Applications/NotchIsland.app"
test -d "$archived_app"
codesign --verify --deep --strict "$archived_app"

cat > "$staging/ExportOptions.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>mac-application</string>
    <key>signingStyle</key><string>manual</string>
    <key>signingCertificate</key><string>-</string>
    <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST

exported_app="$staging/export/NotchIsland.app"
if ! xcodebuild -exportArchive -archivePath "$archive" -exportPath "$staging/export" \
        -exportOptionsPlist "$staging/ExportOptions.plist" || [[ ! -d "$exported_app" ]]; then
    # Some Xcode versions require a certificate for Organizer export. The
    # archive already holds the ad-hoc-signed app and signed nested framework.
    echo "Xcode did not export the ad-hoc app. Copying the signed app from the archive." >&2
    exported_app="$staging/NotchIsland.app"
    ditto "$archived_app" "$exported_app"
fi

codesign --verify --deep --strict "$exported_app"
signature="$(codesign -dv --verbose=4 "$exported_app" 2>&1)"
if ! grep -Fxq 'Signature=adhoc' <<< "$signature"; then
    echo "Expected an ad-hoc signature." >&2
    exit 1
fi
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$exported_app/Contents/Info.plist")" = "$version"
lipo "$exported_app/Contents/MacOS/NotchIsland" -verify_arch arm64
test -f "$exported_app/Contents/Resources/LICENSE"
test -f "$exported_app/Contents/Resources/Licenses/MediaRemoteAdapter/LICENSE"

mv "$archive" "$output/NotchIsland.xcarchive"
mv "$exported_app" "$output/NotchIsland.app"
printf 'Exported %s\n' "$output/NotchIsland.app"
