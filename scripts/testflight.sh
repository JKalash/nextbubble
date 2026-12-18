#!/bin/bash
# Every beta uses the hosted service. Never export the direct-key development build.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! "${2:-}" =~ ^[1-9][0-9]{0,3}$ ||
      ($# != 2 && ! ($# == 3 && "${1:-}" == external-beta && "${3:-}" == --sponsored-practice)) ]]; then
    echo 'Usage: bash scripts/testflight.sh archive|external-beta <build-number> [--sponsored-practice for external-beta only]' >&2
    exit 2
fi
build=$2
case "$1" in
    archive)
        set -- --service-host "${NEXTBUBBLE_SERVICE_HOST:?Set the private hosted service}" \
            --privacy-url "${NEXTBUBBLE_PRIVACY_URL:?Set the privacy URL}"
        ;;
    external-beta)
        # Match the reviewed 297 channel. A shell configured for purchase QA
        # must never route external testers to the subscription-only server.
        set -- --external-beta --service-host nextbubble-api.onrender.com \
            --privacy-url https://nextbubble.app/privacy "${@:3}"
        ;;
    *)
        echo 'Only local hosted exports are supported.' >&2
        exit 2
        ;;
esac
mkdir -p build/TestFlight
exec python3 -I scripts/archive-purchase-qa.py --free-pilot "$@" \
    --team "${DEVELOPMENT_TEAM:?Set the reviewed Apple team}" \
    --revision "${NEXTBUBBLE_SOURCE_REVISION:?Set the reviewed full HEAD revision}" \
    --build "$build" --output "build/TestFlight/$build"
