#!/bin/sh
# Render the overlay's states from the browser mock (headless Chrome, 2x) into $OUT/<os>/<state>-<scheme>.png:
#   tools/preview/render.sh [state ...]        default: every state the mac app's --uitest has a twin for
# Then tools/preview/compare.py puts them next to the macOS app's renders (tools/preview/mac.sh).
set -e
cd "$(dirname "$0")/../.."
OUT=${OUT:-/tmp/overlay-preview}
CHROME=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
[ -f tools/preview/fonts/selawk.ttf ] || sh tools/preview/fonts.sh
STATES=${*:-"icon hover working unread expanded thumb reply working-reply note setup setup-new selector selector-hint"}
PORT=${PORT:-47900}
python3 -m http.server $PORT --bind 127.0.0.1 >/dev/null 2>&1 &
SRV=$!
trap 'kill $SRV' EXIT
sleep 0.6
for os in windows linux; do
  mkdir -p "$OUT/$os"
  for st in $STATES; do
    for sc in light dark; do
      extra=""
      if [ "$st" = setup-new ]; then
        if [ $os = linux ]; then extra="&wayland=1&autostart=0"; else extra="&hotkeys=1,0&autostart=0"; fi
      fi
      "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=2 --window-size=520,560 \
        --virtual-time-budget=2500 --screenshot="$OUT/$os/$st-$sc.png" \
        "http://127.0.0.1:$PORT/ui/index.html?scene=$st&os=$os&scheme=$sc$extra" >/dev/null 2>&1
    done
  done
  echo "rendered $os"
done
