#!/usr/bin/env bash
# Outer-display probe: with the app running (-qaOuterProbe YES), fold through poses and screenshot BOTH displays each time
# (simctl io screenshot --display=1 outer, 3 inner), plus the accessory log the app wrote. Evidence only.
#   shoot.sh UDID OUTDIR
set -uo pipefail
UDID=$1; OUT=$2; B=co.codeconnectors.playscribe; SHA=$(git rev-parse --short HEAD 2>/dev/null || echo nosha)
mkdir -p "$OUT"
xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; sim-use ios fold closed --device "$UDID" >/dev/null 2>&1; sleep 3
xcrun simctl launch "$UDID" $B -qaRoute library/playing -qaOuterProbe YES >/dev/null; sleep 8
n=0
for s in 0 180 130 90:landscape-left 120:portrait 180:landscape-left; do
  n=$((n+1)); ang=${s%%:*}; ori=${s#*:}; [ "$ori" = "$s" ] && ori=portrait
  sim-use ios rotate "$ori" --device "$UDID" >/dev/null 2>&1
  sim-use ios fold "$ang" --device "$UDID" >/dev/null 2>&1; sleep 6
  f="$OUT/$SHA-$(printf %02d $n)-a$ang-$ori"
  for d in 1 3; do xcrun simctl io "$UDID" screenshot --display=$d "$f-display$d.png" >"$f-display$d.err" 2>&1 || echo "display $d screenshot failed: $(cat "$f-display$d.err")"; done
  sim-use ios fold --json --device "$UDID" > "$f-posture.json" 2>&1
  xcrun devicectl device info displays --device "$UDID" 2>&1 | grep -E 'LCD|active|currentOrientation|bounds' > "$f-displays.txt"
  echo "step $n a$ang $ori: $(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]))["data"]["posture"];print("active display",d["activeDisplay"]["id"],d["activeDisplay"]["orientation"])' "$f-posture.json" 2>/dev/null)"
done
C=$(xcrun simctl get_app_container "$UDID" $B data 2>/dev/null)
cp "$C/Documents/outer-probe.txt" "$OUT/outer-probe.txt" 2>/dev/null || echo "no outer-probe.txt written (the app never registered or logged)" | tee "$OUT/outer-probe.txt"
echo "=== accessory log"; cat "$OUT/outer-probe.txt"
