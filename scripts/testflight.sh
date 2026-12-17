#!/bin/bash
# Every beta uses the hosted service. Never export the direct-key development build.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" != archive || ! "${2:-}" =~ ^[1-9][0-9]{0,3}$ || $# != 2 ]]; then
    echo 'Only local hosted exports are supported. Use bash scripts/testflight.sh archive <build-number>.' >&2
    exit 2
fi
mkdir -p build/TestFlight
exec python3 -I scripts/archive-purchase-qa.py --free-pilot \
    --team "${DEVELOPMENT_TEAM:?Set the reviewed Apple team}" \
    --service-host "${NEXTBUBBLE_SERVICE_HOST:?Set the private hosted service}" \
    --privacy-url "${NEXTBUBBLE_PRIVACY_URL:?Set the privacy URL}" \
    --revision "${NEXTBUBBLE_SOURCE_REVISION:?Set the reviewed full HEAD revision}" \
    --build "$2" --output "build/TestFlight/$2"
