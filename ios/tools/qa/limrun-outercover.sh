#!/usr/bin/env bash
# Evidence run (Quinn, 14 Dec): does the outer-display cover (#916) show on the beta 3 build, and do Off / Still / Animated work?
# One short Limrun Duo session, built from this checkout (the beta 3 tag). Credits ~2 per simulator minute: hard cap 9 min.
#   LIM_API_KEY=... ios/tools/qa/limrun-outercover.sh OUTDIR
set -uo pipefail
OUT=${1:?outdir}; : "${LIM_API_KEY:?set LIM_API_KEY}"
cd "$(dirname "$0")/../.."; mkdir -p "$OUT"
V=0.63.0; LIM="npx -y lim@$V ios"; LX="npx -y lim@$V xcode"; B=co.codeconnectors.playscribe
t0=$(date +%s); mark() { echo "[+$(( $(date +%s)-t0 ))s] $*"; }
X=$($LX create --json | python3 -c 'import json,sys;print(json.load(sys.stdin)["metadata"]["id"])'); mark "xcode $X"
$LX build . --id "$X" --scheme Playscribe --xcodegen-spec project.yml --xcode-version 27.1 2>&1 | tail -2; mark built
ID=$($LIM create "$X" --attach --model iphone-duo --os-version 27 --inactivity-timeout 3m --hard-timeout 9m --json | grep -o 'ios_[A-Za-z0-9_]*' | head -1); mark "ios $ID"
trap '$LIM delete "$ID" >/dev/null 2>&1; $LX delete "$X" >/dev/null 2>&1; echo "left: $($LIM list 2>&1 | tr "\n" " ")"' EXIT
$LIM session start --id "$ID" >/dev/null 2>&1 || true
shot() { # name display
  $LIM screenshot "$OUT/$1-$2.png" --display "$2" --format png --size full --id "$ID" 2>&1 | tail -1
  $LIM element-tree --visible-only --json --id "$ID" > "$OUT/$1-$2-tree.json" 2>/dev/null || true; }
disp() { $LIM fold --json --id "$ID" 2>&1 | python3 -c 'import json,sys;d=json.load(sys.stdin);print("displays:",[(x["id"],x["active"]) for x in d["displays"]])' 2>&1; }
launch() { $LIM terminate-app $B --id "$ID" >/dev/null 2>&1; sleep 1; $LIM simctl --id "$ID" -- launch booted $B -qaRoute library/playing "$@" 2>&1 | tail -1; sleep 5; }
$LIM fold 0 --orientation portrait --id "$ID" 2>&1 | tail -1; sleep 2
for m in animated still off; do
  launch -outerCoverMode $m; mark "mode $m closed"; shot "01-$m-closed" outer
  $LIM fold 180 --orientation portrait --id "$ID" 2>&1 | tail -1; sleep 5; mark "mode $m open flat"; disp
  shot "02-$m-open" outer; shot "02-$m-open" inner
  sleep 6; shot "03-$m-open-6s-later" outer
  $LIM fold 0 --orientation portrait --id "$ID" 2>&1 | tail -1; sleep 3
done
# Settings row (default mode, simulator always shows it), then camera prompt check with the cover on
launch -qaRoute settings/outer; $LIM fold 180 --orientation portrait --id "$ID" 2>&1 | tail -1; sleep 5; shot 04-settings-outer-row inner; shot 04-settings-outer-row outer
$LIM terminate-app $B --id "$ID" >/dev/null 2>&1; $LIM simctl --id "$ID" -- launch booted $B 2>&1 | tail -1; sleep 6
$LIM fold 180 --orientation portrait --id "$ID" 2>&1 | tail -1; sleep 6; shot 05-default-open-fresh inner; shot 05-default-open-fresh outer
grep -il "camera" "$OUT"/*-tree.json 2>/dev/null | sed 's/^/tree mentions camera: /'
$LIM simctl --id "$ID" -- spawn booted log show --last 3m --predicate 'subsystem CONTAINS "camera" OR eventMessage CONTAINS "Camera" OR process == "Playscribe"' --style compact 2>&1 | grep -i -E "camera|accessory|outer" | head -30 > "$OUT/log-camera.txt"; wc -l "$OUT/log-camera.txt"
mark done
