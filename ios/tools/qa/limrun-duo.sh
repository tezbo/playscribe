#!/usr/bin/env bash
# Shoot the real app on a Limrun iPhone Duo (real hinge, native-scale stills, optional video).
# Needs LIM_API_KEY in the environment (never in a file or the command line). Costs trial/plan credits
# (~2 per simulator minute): the instance is deleted on exit.
#
#   LIM_API_KEY=... ios/tools/qa/limrun-duo.sh OUTDIR "ROUTE" "ANGLE[:ORIENTATION] ..." [extra launch args]
#   e.g. ios/tools/qa/limrun-duo.sh /tmp/shots gamepage/dawnwalker "0 180 90:landscape-left" -qaAppearance dark
#
# Per step it saves NN-<angle>-<orientation>-<display>.png (full resolution) and the active displays.
# Record motion with RECORD=1 (one mp4 for the whole run). Simulated alerts with PUSH and PUSH_GAME (see the end).
set -euo pipefail
OUT=${1:?outdir}; ROUTE=${2:?route}; STEPS=${3:?steps}; shift 3 || true
: "${LIM_API_KEY:?set LIM_API_KEY}"
cd "$(dirname "$0")/../.."          # ios/
# `lim` is Limrun's official CLI (docs.limrun.com: npm install -g lim; repo limrun-inc/typescript-sdk). Pinned to the version tested
# on 24 Nov 2026; bump deliberately after checking its release notes.
LIM_VERSION=0.63.0
LIM_X="npx -y lim@$LIM_VERSION xcode"
LIM="npx -y lim@$LIM_VERSION ios"; mkdir -p "$OUT"
ID=$($LIM create --model iphone-duo --os-version 27 --inactivity-timeout 10m --hard-timeout 30m --json \
  | python3 -c 'import json,sys;print(json.load(sys.stdin)["metadata"]["id"])')
X=$($LIM_X create --json | python3 -c 'import json,sys;print(json.load(sys.stdin)["metadata"]["id"])')
trap '$LIM delete "$ID" >/dev/null 2>&1; $LIM_X delete "$X" >/dev/null 2>&1' EXIT
$LIM_X attach-simulator "$ID" --id "$X" >/dev/null
$LIM_X build . --id "$X" --scheme Playscribe --xcodegen-spec project.yml --xcode-version 27.1 | tail -2
[ -n "${RECORD:-}" ] && $LIM record start --id "$ID" >/dev/null 2>&1 || true
# NOTE: `lim ios launch-app` (24 Nov) has no launch-argument option, only --env, so -qaRoute and the other
# -qa flags cannot be passed here and the first-run tour shows. Use duo-poses.yml (sim-use on CI) for routes.
$LIM launch-app co.codeconnectors.playscribe --detach --id "$ID" >/dev/null
sleep 6; n=0
for s in $STEPS; do
  n=$((n+1)); ang=${s%%:*}; ori=${s#*:}; [ "$ori" = "$s" ] && ori=portrait
  $LIM fold "$ang" --orientation "$ori" --id "$ID" | tail -1; sleep 4
  act=$($LIM fold --json --id "$ID" | python3 -c 'import json,sys;d=json.load(sys.stdin);print([x["id"] for x in d["displays"] if x["active"]][0])')
  $LIM screenshot "$OUT/$(printf %02d $n)-$ang-$ori-$act.png" --display "$act" --format png --size full --id "$ID" | tail -1
done
# PUSH="persona/apex-out.apns ..." (paths under ios/tools/qa/): simulated alerts, the way Jun's persona sessions use them
# (jun-alert-test-push, /mnt/project-files/jun/alert-test-push.md). The app asks for alert permission under -qaRoute
# ask-notifications and Allow is tapped; PUSH_GAME (an IGDB id) is then added through the real search path. Each payload is
# pushed twice: with the app in front (no banner, N-7: the in-app pill), then with the app closed (a banner, tapped: the update
# opens, and the app's qa-last-response.txt says what the tap delivered).
if [ -n "${PUSH:-}" ]; then
  B=co.codeconnectors.playscribe; QA=tools/qa
  shot() { $LIM screenshot "$OUT/$1.png" --display outer --format png --size full --id "$ID" | tail -1
           $LIM element-tree --visible-only --json --id "$ID" > "$OUT/$1-tree.json" 2>/dev/null || true; }
  # simctl's stdin is not forwarded by lim (run 47739355856: "data isn't in the correct format"), so the payload goes up first and
  # simctl pushes the uploaded file by the path push-file reports.
  push() { local j r; j=$($LIM push-file "$QA/$1" "$(basename "$1")" --json --id "$ID"); echo "push-file: $j" | tail -1
           r=$(printf '%s' "$j" | python3 -c '
import json,sys
def walk(v):
    if isinstance(v,dict): [walk(x) for x in v.values()]
    elif isinstance(v,list): [walk(x) for x in v]
    elif isinstance(v,str) and v.endswith(sys.argv[1]) and "/" in v: print(v); sys.exit()
walk(json.loads(sys.stdin.read().strip().splitlines()[-1]))' "$(basename "$1")")
           echo "push $1 via $r"; $LIM simctl --id "$ID" -- push booted $B "$r" | tail -1 || echo "push $1: simctl push failed"; }
  launch() { $LIM terminate-app $B --id "$ID" >/dev/null 2>&1 || true; sleep 1; $LIM simctl --id "$ID" -- launch booted $B "$@" | tail -1; }
  $LIM fold 0 --orientation portrait --id "$ID" | tail -1; sleep 3
  launch -qaRoute ask-notifications; sleep 5; shot push-00-ask
  allowed=1; $LIM tap-element --ax-label Allow --id "$ID" | tail -1 || { allowed=0; echo "push: no Allow button"; }; sleep 2
  [ -n "${PUSH_GAME:-}" ] && { launch -qaRoute "add-via-search/$PUSH_GAME/library"; sleep 12; shot push-01-library; }
  n=0
  for p in $PUSH; do
    n=$((n+1)); name=$(basename "$p" .apns)
    launch; sleep 5; push "$p"; sleep 1; shot "push-$n-$name-1-foreground"
    $LIM terminate-app $B --id "$ID" >/dev/null 2>&1 || true; sleep 3
    push "$p"; sleep 1
    # tap-element never finds the banner (Jun, beta 2), but it shows on the closed display about 1.5 s after the push with its
    # centre near (200, 62) pt, so tap there at once, then shoot. Only after Allow: without it no banner comes and that point is
    # a home-screen icon (run 47739355856 opened another app).
    if [ "$allowed" = 1 ]; then $LIM tap 200 62 --id "$ID" | tail -1; else echo "push $name: alerts not allowed, no banner to tap"; fi
    shot "push-$n-$name-2-after-tap"
    sleep 8; shot "push-$n-$name-3-opened"
    if $LIM pull-file Documents/qa-last-response.txt "$OUT/push-$n-$name-response.txt" --bundle-id $B --container-type data --id "$ID" >/dev/null 2>&1
    then echo "push $name: the tap delivered $(cat "$OUT/push-$n-$name-response.txt")"; else echo "push $name: no qa-last-response.txt"; fi
  done
fi
[ -n "${RECORD:-}" ] && $LIM record stop --output "$OUT/run.mp4" --id "$ID" || true
