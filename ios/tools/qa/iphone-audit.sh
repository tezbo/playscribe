#!/usr/bin/env bash
# s-07-iphone-audit (no app changes): stills and frame dumps of the main screens on a plain iPhone, std and AX5, portrait and
# landscape, one device per run. Needs sim-use. Evidence only.
#   ios/tools/qa/iphone-audit.sh UDID OUTDIR LABEL
# Each step saves <LABEL>-<route>-<orientation>-<size>-shot.png and -ui.txt, and one line in poses.txt: the screen size and the pose
# the app derived (a plain iPhone has no reserved regions, so portrait must read closed).
set -uo pipefail
UDID=$1; OUT=$2; LABEL=$3
B=co.codeconnectors.playscribe
AX5=UICTContentSizeCategoryAccessibilityXXXL
ROUTES=${ROUTES:-"demo sort/updated three-update many-updates/updates gamepage/dawnwalker ps5-state/dawnwalker/live no-notes-update/dawnwalker settings add first-run"}
mkdir -p "$OUT"
shoot() { # route orientation size
  local route=$1 ori=$2 size=$3 args=() f
  xcrun simctl terminate "$UDID" $B >/dev/null 2>&1
  [ "$size" = ax5 ] && args=(-UIPreferredContentSizeCategoryName "$AX5")
  xcrun simctl launch "$UDID" $B -qaRoute "$route" -qaOrientation "$ori" ${args[@]+"${args[@]}"} >/dev/null 2>&1
  # A landscape launch rotates after the app is up: at AX5 the first seconds are the portrait cover mid-turn (Iris, #838). Give it time.
  if [ "$ori" = landscape ]; then sleep 15; else sleep 9; fi
  f="$OUT/$LABEL-$(echo "$route" | tr '/' '_')-$ori-$size"
  xcrun simctl io "$UDID" screenshot "$f-shot.png" >/dev/null 2>&1
  [ "$(wc -c < "$f-shot.png" 2>/dev/null || echo 0)" -ge 20000 ] || { sleep 4; xcrun simctl io "$UDID" screenshot "$f-shot.png" >/dev/null 2>&1; }
  sim-use ui --device "$UDID" > "$f-ui.txt" 2>&1
  if [ -n "${SCROLLED:-}" ]; then   # one swipe up from the middle of the screen, for what sits under the tab bar at rest
    if [ "$ori" = landscape ]; then sim-use swipe --from 800,330 --to 800,150 --duration 0.7 --device "$UDID" >/dev/null 2>&1
    else sim-use swipe --from 400,700 --to 400,300 --duration 0.7 --device "$UDID" >/dev/null 2>&1; fi
    sleep 2
    xcrun simctl io "$UDID" screenshot "$f-scrolled-shot.png" >/dev/null 2>&1
  fi
  echo "$LABEL $route $ori $size: $(head -1 "$f-ui.txt" | cut -c1-60) | $(grep -o 'pose: [a-zA-Z]*' "$f-ui.txt" | head -1)" | tee -a "$OUT/poses.txt"
}
# Portrait first, then landscape, so a turned launch cannot colour the next one.
for ori in portrait landscape; do
  for size in std ax5; do
    for r in $ROUTES; do shoot "$r" "$ori" "$size"; done
  done
done
xcrun simctl terminate "$UDID" $B >/dev/null 2>&1
