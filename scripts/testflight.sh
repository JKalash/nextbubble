#!/bin/bash
# Archive the personal/BYOK app, or upload an existing archive to TestFlight.
set -euo pipefail
cd "$(dirname "$0")/.."
action=${1:-}
number=${2:-}
if [[ ! "$number" =~ ^[1-9][0-9]{0,3}$ ]] || [[ "$action" != archive && "$action" != upload ]]; then
    echo 'Usage: bash scripts/testflight.sh archive|upload <build-number 1-9999>' >&2
    exit 2
fi
out="build/TestFlight/$number"
archive="$out/NextBubble.xcarchive"
if [[ "$action" == archive ]]; then
    if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
        echo 'Commit changes before archiving so NBSourceRevision identifies the source.' >&2
        exit 1
    fi
    if [[ -e "$archive" ]]; then
        echo "Archive already exists: $archive. Choose a new build number." >&2
        exit 1
    fi
    xcodebuild -project NextBubble.xcodeproj -scheme NextBubble \
        -configuration Release -destination 'generic/platform=iOS' \
        -archivePath "$archive" -derivedDataPath "$out/DerivedData" \
        -allowProvisioningUpdates DEVELOPMENT_TEAM=43S54AHEMG \
        TRANSLATE_BUNDLE_BASE=com.jkalash.nextbubble CURRENT_PROJECT_VERSION="$number" \
        NEXTBUBBLE_SOURCE_REVISION="$(git rev-parse HEAD)" archive
else
    test -d "$archive" || { echo "Missing archive: $archive" >&2; exit 1; }
    xcodebuild -exportArchive -archivePath "$archive" \
        -exportOptionsPlist Config/TestFlightExport.plist \
        -exportPath "$out/Upload" -allowProvisioningUpdates
fi
