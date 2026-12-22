#!/bin/sh
# Exports the Grindr ads from ads.html to PNG at exact pixel size (plus @2x masters).
set -e
cd "$(dirname "$0")"
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
mkdir -p export
shot() { # name width height
  for scale in 1 2; do
    suffix=""; [ "$scale" = 2 ] && suffix="@2x"
    "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=$scale \
      --window-size=$2,$3 --virtual-time-budget=2000 \
      --screenshot="$PWD/export/nextbubble-grindr-$1-$2x$3$suffix.png" \
      "file://$PWD/ads.html?ad=$1" >/dev/null 2>&1
  done
}
shot a-interstitial 320 480
shot b-interstitial 320 480
shot c-interstitial 320 480
shot d-interstitial 320 480
shot a-banner 300 250
shot b-banner 300 250
shot c-banner 300 250
shot d-banner 300 250
"$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=2 \
  --window-size=1420,1060 --virtual-time-budget=2000 \
  --screenshot="$PWD/export/preview-sheet.png" "file://$PWD/ads.html" >/dev/null 2>&1
