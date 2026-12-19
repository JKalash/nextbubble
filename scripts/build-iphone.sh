#!/bin/bash
# Build (and optionally install) NextBubble for an iPhone from one Git commit,
# excluding all working-tree changes. Hosted builds check the live server first.
#
# Personal build:
#   DEVELOPMENT_TEAM=... bash scripts/build-iphone.sh <commit-or-tag> <build-number>
# Hosted beta build & install (checks live server parity first):
#   bash scripts/build-iphone.sh --hosted [--install <device>] <commit-or-tag> <build-number>
set -euo pipefail
cd "$(dirname "$0")/.."

hosted=0
device=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --hosted)
            hosted=1
            shift
            ;;
        --install)
            [[ $# -ge 2 && -n "$2" ]] || { echo 'Missing device identifier for --install' >&2; exit 2; }
            device="$2"
            shift 2
            ;;
        --)
            shift
            break
            ;;
        -*)
            echo "Unknown option: $1" >&2
            exit 2
            ;;
        *)
            break
            ;;
    esac
done

[[ $# == 2 && "$2" =~ ^[1-9][0-9]{0,3}$ ]] || {
    echo 'Usage: bash scripts/build-iphone.sh [--hosted] [--install <device>] <commit-or-tag> <build-number 1-9999>' >&2
    exit 2
}
sha=$(git rev-parse --verify --end-of-options "$1^{commit}")
build_number="$2"

# An installed build number must continue to identify the same source.
tag="iphone-build-$build_number"
if git show-ref --verify --quiet "refs/tags/$tag"; then
    recorded=$(git rev-parse --verify "refs/tags/$tag^{commit}")
    if [[ "$recorded" != "$sha" ]]; then
        echo "$tag already identifies $recorded. Choose a new build number for $sha." >&2
        exit 2
    fi
fi

service_host="${NEXTBUBBLE_SERVICE_HOST:-}"
if [[ $hosted -eq 1 ]]; then
    service_host="${service_host:-nextbubble-api.onrender.com}"
    privacy_url="${NEXTBUBBLE_PRIVACY_URL:-https://nextbubble.app/privacy}"
    shortcut_url="${NEXTBUBBLE_CAPTURE_SHORTCUT_URL:-https://www.icloud.com/shortcuts/ce1693b7fce3489e8f1c84a9f109c556}"
    bundle_base="${TRANSLATE_BUNDLE_BASE:-com.jkalash.nextbubble}"
    team="${DEVELOPMENT_TEAM:-43S54AHEMG}"
else
    team="${DEVELOPMENT_TEAM:?Set the local Apple development team}"
fi

# Never hand the phone a hosted build against an outdated or broken server.
if [[ $hosted -eq 1 || -n "$service_host" ]]; then
    python3 -I scripts/ship.py check-server "$sha" --host "$service_host" --build "$build_number"
fi

out=$(mktemp -d "${TMPDIR:-/tmp}/nextbubble-device.XXXXXXXX")
mkdir "$out/source"
git archive "$sha" | tar -xf - -C "$out/source"
cd "$out/source"

if [[ $hosted -eq 1 ]]; then
    allowance=$(python3 -I scripts/check-release.py --print-allowance)
    xcodegen generate --spec hosted.yml > "$out/xcodegen.log" 2>&1
    pin="project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
    mkdir -p "NextBubbleHosted.xcodeproj/$(dirname "$pin")"
    cp "NextBubble.xcodeproj/$pin" "NextBubbleHosted.xcodeproj/$pin"
    xcodebuild -project NextBubbleHosted.xcodeproj -scheme NextBubble -configuration Debug \
        -destination 'generic/platform=iOS' -jobs 3 -derivedDataPath "$out/build" \
        -onlyUsePackageVersionsFromResolvedFile \
        DEVELOPMENT_TEAM="$team" TRANSLATE_BUNDLE_BASE="$bundle_base" \
        CURRENT_PROJECT_VERSION="$build_number" NEXTBUBBLE_SOURCE_REVISION="$sha" \
        NEXTBUBBLE_SERVICE_HOST="$service_host" NEXTBUBBLE_PRIVACY_URL="$privacy_url" \
        NEXTBUBBLE_CAPTURE_SHORTCUT_URL="$shortcut_url" \
        NEXTBUBBLE_DAILY_ALLOWANCE="$allowance" build > "$out/build.log" 2>&1 || {
        tail -30 "$out/build.log"
        exit 1
    }
else
    xcodebuild -project NextBubble.xcodeproj -scheme NextBubble -configuration Debug \
        -destination 'generic/platform=iOS' -jobs 3 -derivedDataPath "$out/build" \
        DEVELOPMENT_TEAM="$team" CURRENT_PROJECT_VERSION="$build_number" \
        NEXTBUBBLE_SOURCE_REVISION="$sha" build > "$out/build.log" 2>&1 || {
        tail -30 "$out/build.log"
        exit 1
    }
fi

app="$out/build/Build/Products/Debug-iphoneos/NextBubble.app"
codesign --verify --deep --strict "$app"
for bundle in "$app" "$app"/PlugIns/*.appex; do
    test "$(plutil -extract NBSourceRevision raw "$bundle/Info.plist")" = "$sha"
    test "$(plutil -extract CFBundleVersion raw "$bundle/Info.plist")" = "$build_number"
    if [[ $hosted -eq 1 ]]; then
        test "$(plutil -extract NBSERVICE_HOST raw "$bundle/Info.plist")" = "$service_host"
    fi
done
printf 'Verified build %s from %s\n%s\n' "$build_number" "$sha" "$app"

if [[ -n "$device" ]]; then
    xcrun devicectl device install app --device "$device" "$app"
fi
