#!/bin/sh
# Render the macOS app's states (../macos, `--uitest <state> --light|--dark`) into $OUT/mac/<state>-<scheme>.png,
# cropped to the same 520x560 stage the browser previews use. Needs a built ../macos/build/ProminenceOverlay.app
# and Screen Recording for the terminal (screencapture). The selector states cover the whole screen: their capture
# is cropped to the stage and the hint capsule (drawn near the top of the screen) is cut out separately.
set -e
cd "$(dirname "$0")/../.."
OUT=${OUT:-/tmp/overlay-preview}
B=${MAC_APP:-../macos/build/ProminenceOverlay.app/Contents/MacOS/ProminenceOverlay}
mkdir -p "$OUT/mac"
STATES=${*:-"icon hover working unread expanded thumb reply working-reply note setup setup-new selector selector-hint"}
# the stage's orange block must be in the shot (a capture taken before the stage is up shows whatever is on screen)
staged() { python3 -c "
from PIL import Image; import sys
im = Image.open(sys.argv[1]).convert('RGB'); k = im.width / 520
r, g, b = im.getpixel((int(52 * k), int(430 * k)))
sys.exit(0 if r > g > b and r - b > 60 else 1)" "$1"; }
shoot() {  # state scheme
  log="$OUT/mac/uitest.txt"
  "$B" --uitest "$1" --$2 > "$log" 2>&1 &
  pid=$!
  sleep 2.2
  set -- "$1" "$2" $(grep RECT "$log")
  case $1 in
    selector*) screencapture -x "$OUT/mac/full-$1-$2.png"
               python3 tools/preview/compare.py --mac-selector "$OUT/mac/full-$1-$2.png" "$4" "$5" "$6" "$7" \
                 "$OUT/mac/$1-$2.png" ;;
    *) screencapture -x -R"$4,$5,$6,$7" "$OUT/mac/$1-$2.png" ;;
  esac
  kill $pid 2>/dev/null || true
  wait $pid 2>/dev/null || true
  rm -f "$OUT"/mac/full-*.png "$log"
  sleep 0.5
}
for st in $STATES; do
  for sc in light dark; do
    for try in 1 2 3 4; do
      shoot "$st" "$sc"
      staged "$OUT/mac/$st-$sc.png" && break
      echo "retry $st-$sc"
      rm -f "$OUT/mac/$st-$sc.png"
    done
  done
done
rm -f "$OUT"/mac/full-*.png
echo "rendered mac"
