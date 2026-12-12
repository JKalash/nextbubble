#!/bin/bash
# Build the personal app from one Git commit, excluding all working-tree changes.
# DEVELOPMENT_TEAM=... bash scripts/build-iphone.sh <commit-or-tag> <build-number>
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 2 && "$2" =~ ^[1-9][0-9]{0,3}$ ]] || {
    echo 'Usage: bash scripts/build-iphone.sh <commit-or-tag> <build-number 1-9999>' >&2
    exit 2
}
sha=$(git rev-parse --verify --end-of-options "$1^{commit}")
# An installed build number must continue to identify the same source.
tag="iphone-build-$2"
if git show-ref --verify --quiet "refs/tags/$tag"; then
    recorded=$(git rev-parse --verify "refs/tags/$tag^{commit}")
    if [[ "$recorded" != "$sha" ]]; then
        echo "$tag already identifies $recorded. Choose a new build number for $sha." >&2
        exit 2
    fi
fi
: "${DEVELOPMENT_TEAM:?Set the local Apple development team}"
out=$(mktemp -d "${TMPDIR:-/tmp}/nextbubble-device.XXXXXXXX")
mkdir "$out/source"
git archive "$sha" | tar -xf - -C "$out/source"
cd "$out/source"
xcodebuild -project NextBubble.xcodeproj -scheme NextBubble -configuration Debug \
    -destination 'generic/platform=iOS' -jobs 3 -derivedDataPath "$out/build" \
    DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" CURRENT_PROJECT_VERSION="$2" \
    NEXTBUBBLE_SOURCE_REVISION="$sha" build > "$out/build.log" 2>&1 || {
    tail -30 "$out/build.log"
    exit 1
}
app="$out/build/Build/Products/Debug-iphoneos/NextBubble.app"
codesign --verify --deep --strict "$app"
for bundle in "$app" "$app"/PlugIns/*.appex; do
    test "$(plutil -extract NBSourceRevision raw "$bundle/Info.plist")" = "$sha"
    test "$(plutil -extract CFBundleVersion raw "$bundle/Info.plist")" = "$2"
done
printf 'Verified build %s from %s\n%s\n' "$2" "$sha" "$app"
