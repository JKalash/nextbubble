#!/bin/bash
# Keep the signed RevenueCat rehearsal separate from free pilot exports.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 1 || ! "${1:-}" =~ ^[1-9][0-9]{0,3}$ ]]; then
    echo 'Usage: bash scripts/purchase-qa.sh <build-number>' >&2
    exit 2
fi
build="$1"
# Parse only allowlisted public build values. Never execute local configuration.
config=Config/PurchaseQA.local.xcconfig
if [[ -f "$config" ]]; then
    while IFS='=' read -r name value || [[ -n "$name" ]]; do
        case "$name" in
            DEVELOPMENT_TEAM|NEXTBUBBLE_RC_PUBLIC_KEY|NEXTBUBBLE_PRIVACY_URL|NEXTBUBBLE_SERVICE_HOST)
                if [[ -z "${!name:-}" ]]; then export "$name=$value"; fi ;;
        esac
    done < "$config"
fi
: "${NEXTBUBBLE_RC_PUBLIC_KEY:?Set the RevenueCat Apple public SDK key}"
set -- --trial-first \
    --team "${DEVELOPMENT_TEAM:?Set the reviewed Apple team}" \
    --service-host "${NEXTBUBBLE_SERVICE_HOST:?Set the isolated purchase QA hostname}" \
    --privacy-url "${NEXTBUBBLE_PRIVACY_URL:?Set the privacy URL}" \
    --revision "${NEXTBUBBLE_SOURCE_REVISION:?Set the reviewed full HEAD revision}" \
    --monthly-sku com.jkalash.nextbubble.pro.monthly \
    --annual-sku com.jkalash.nextbubble.pro.yearly \
    --build "$build" --output "build/PurchaseQA/$build"

case "${NEXTBUBBLE_SPONSORED_PRACTICE:-NO}" in
    YES)
        set -- "$@" --sponsored-practice --practice-host "${NEXTBUBBLE_PRACTICE_HOST:?Set the reviewed EU practice hostname}"
        ;;
    NO)
        if [[ -n "${NEXTBUBBLE_PRACTICE_HOST:-}" ]]; then
            echo 'Unset NEXTBUBBLE_PRACTICE_HOST when sponsored practice is off.' >&2
            exit 2
        fi
        ;;
    *) echo 'NEXTBUBBLE_SPONSORED_PRACTICE must be YES or NO.' >&2; exit 2 ;;
esac

changes="$(git status --porcelain --untracked-files=normal)"
if [[ -n "$changes" ]]; then
    echo 'Purchase QA requires a clean checkout of the reviewed commit.' >&2
    exit 2
fi
mkdir -p build/PurchaseQA
exec python3 -I scripts/archive-purchase-qa.py "$@"
