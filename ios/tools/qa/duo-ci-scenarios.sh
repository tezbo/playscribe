#!/usr/bin/env bash
# Quinn's five cloud runs on a booted, app-installed iPhone Duo (hosted runner or Mac). Needs sim-use.
#   ios/tools/qa/duo-ci-scenarios.sh UDID OUTDIR [scenario ...]    (default: all)   scenarios: kc155 norun143 likely152 tourgate-std tourgate-ax5 tourgate-<std|ax5>-<book|open-landscape|tabletop|open-portrait|closed-landscape|closed-portrait|closed> bug090 reported744 readtime tour libplace listplace noart headerart continuity trailer closedax5 schemes video axchips deckwide plusend switchax switchtt rails heroswipe herolong removemenu lane fullscreen inline blocked tour notify personapush companion fsxctest foldfails
# Pose sweeps shoot the fold poses first and the cover display last (tourgate, welcomegate): a landscape launch on the cover left later folds stuck.
# Every step saves <sha>-<scenario>-<step>-<display>-shot.png and -ui.txt (outline with frames, ids and the pose line).
set -uo pipefail
UDID=$1; OUT=$2; shift 2; FAILED=""; SCEN=${*:-continuity trailer closedax5 schemes video}
SHA=${DUO_SHA:-$(git rev-parse --short HEAD 2>/dev/null || echo nosha)}; B=co.codeconnectors.playscribe; mkdir -p "$OUT"  # DUO_SHA: the commit whose app is installed (a run that shoots several branches)
AX5=UICTContentSizeCategoryAccessibilityXXXL
# Timing (Sprint 3 retro, card qa-gate-runs-fit-the-clock). Every still logs "+Ns" since the last launch or fold, with the wall
# clock, so a first dispatch shows how long each state took to appear. DUO_DEADLINE (epoch seconds, set by the workflow a few
# minutes inside the job cap) cuts the run cleanly: a scenario or tour pose that would not finish in time is not started, is named
# under "CUT FOR TIME", and fails the run, so the artifacts upload and a part-shot run never reads as a pass.
T0=$(date +%s); MARK=$T0; DEADLINE=${DUO_DEADLINE:-0}; CUT=""
mark() { MARK=$(date +%s); }
since() { echo "+$(( $(date +%s) - MARK ))s $(date -u +%H:%M:%S)Z"; }
# timeleft SECONDS LABEL: true when SECONDS still fit before the deadline; otherwise records LABEL as cut.
timeleft() { [ "$DEADLINE" -gt 0 ] || return 0; local left=$(( DEADLINE - $(date +%s) ))
  [ "$left" -ge "$1" ] && return 0
  echo "CUT FOR TIME: $2 needs about $1 s, $left s left before the job cap; not started"; CUT="$CUT $2"; return 1; }
# burst SCENARIO STEP [COUNT] [GAP]: COUNT stills GAP s apart on the active display, no outline reads (a tree read takes seconds),
# each named with its seconds since the last mark. For a new scenario's first dispatch and for short-lived UI (pills, banners):
# start the slow action in the background with & and burst at once (lessons-qa, 12 Dec).
burst() { local d n i; d=$(did); [ "$d" = 3 ] && n=inner || n=outer
  for i in $(seq 1 "${3:-6}"); do local t=$(( $(date +%s) - MARK ))
    xcrun simctl io "$UDID" screenshot --display=$d "$OUT/$SHA-$1-$2-b$i-t${t}s-$n-shot.png" >/dev/null 2>&1
    echo "burst $1 $2 $i: $(since)"; sleep "${4:-0.5}"; done; }
# Rotate first, fold second, then check the active display matches the angle (inner for any open angle, outer for 0); redo once if not.
fold() {
  for try in 1 2 3; do
    sim-use ios rotate "${2:-portrait}" --device "$UDID" >/dev/null 2>&1; sim-use ios fold "$1" --device "$UDID" >/dev/null 2>&1; sleep 5
    local d o; read -r d o <<<"$(sim-use ios fold --json --device "$UDID" 2>/dev/null | python3 -c 'import json,sys;a=json.load(sys.stdin)["data"]["posture"]["activeDisplay"];print(a["id"],a["orientation"])' 2>/dev/null || echo "1 ?")"
    # inner display must also report the requested orientation (portrait above 0 deg is Tabletop below 140, landscape is Book)
    LASTFOLD="$1 ${2:-portrait}"; mark
    { [ "$1" = 0 ] && [ "$d" = 1 ]; } || { [ "$1" != 0 ] && [ "$d" = 3 ] && [ "$o" = "${2:-portrait}" ]; } && return 0
    echo "fold $1 ${2:-portrait}: display $d orientation $o is wrong, retry $try"
  done
  # One recovery before giving up (beta 8 gate: after a launch the simulator's fold stayed on the cover display for every try, and
  # only a fresh app start brought it back). Close the fold, start the app again with the same arguments, and try three more times.
  if [ "${FOLD_RECOVER:-1}" = 1 ] && [ -n "${LAUNCHED:-}" ] && [ "${IN_RECOVERY:-0}" = 0 ]; then
    echo "fold $1 ${2:-portrait}: no pose after 3 tries; restarting the app once"
    xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; sim-use ios rotate portrait --device "$UDID" >/dev/null 2>&1; sim-use ios fold 0 --device "$UDID" >/dev/null 2>&1; sleep 5
    # shellcheck disable=SC2086
    xcrun simctl launch "$UDID" $B $LAUNCHED >/dev/null 2>&1; sleep 10
    IN_RECOVERY=1; fold "$@"; local rc=$?; IN_RECOVERY=0; return $rc
  fi
  # Diagnostic (run 51655136064: the first fold of a fresh run stayed on the cover display; was the app alive?): app process, crash
  # reports, the fold JSON and a shot of each display, so the next failure names its cause.
  echo "fold diag: app process: $(xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | grep -c playscribe) entries"
  echo "fold diag: crash reports: $(ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i playscribe | tr '\n' ' ')"
  echo "fold diag: fold json: $(sim-use ios fold --json --device "$UDID" 2>&1 | tr -d '\n' | cut -c1-400)"
  xcrun simctl io "$UDID" screenshot --display=1 "$OUT/fold-fail-display1.png" >/dev/null 2>&1
  xcrun simctl io "$UDID" screenshot --display=3 "$OUT/fold-fail-display3.png" >/dev/null 2>&1
  echo "FOLD FAILED: $1 ${2:-portrait} could not be produced after 3 tries; no shot of this pose is valid" >&2; exit 1; }
did() { sim-use ios fold --json --device "$UDID" 2>/dev/null | python3 -c 'import json,sys;print(json.load(sys.stdin)["data"]["posture"]["activeDisplay"]["id"])' 2>/dev/null || echo 1; }
# Swipe until two consecutive outlines are identical (page cannot scroll further), up to 20 swipes; logs the final qa offset.
scroll_end() { # fromX,fromY toX,toY label
  local prev="" cur i
  for i in $(seq 1 20); do
    sim-use swipe --from "$1" --to "$2" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    cur=$(sim-use ui --device "$UDID" 2>&1 | grep -v 'poseProbe' | md5sum)
    [ "$cur" = "$prev" ] && break; prev=$cur
  done
  echo "scroll end ($3): $i swipes; $(sim-use ui --device "$UDID" 2>&1 | grep -o 'qa-page[^"]*' | head -1)"; }
# qa-page offset and the first three visible rows (id and label) after each step, for position-loss checks (row 8).
state() { echo "state $1: $(sim-use ui --device "$UDID" 2>/dev/null | grep -o 'qa-page: [^"]*' | head -1) | first rows: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E '^ +@[0-9]+ +(Button|Cell|StaticText|Heading) ' | grep -vE 'qa-|poseProbe|foldAudit|libraryDuo' | head -3 | cut -c1-90 | tr '\n' ';')"; }
snap() { # scenario step
  local d; d=$(did); local n; [ "$d" = 3 ] && n=inner || n=outer
  local f="$OUT/$SHA-$1-$2-$n"
  # bug-090: a still taken while the window turned (-qaOrientation) showed the portrait layout stretched to landscape, with the
  # portrait clock pill over Back; the outline beside it was the settled layout. After such a launch, shoot until two frames 1 s
  # apart match (at most 4). Only then: other steps catch timed states (auto-hiding controls, mid-swipe) that must not wait.
  local i prev="" tries=1; [ "${TURNED:-0}" = 1 ] && tries=4; TURNED=0
  for i in $(seq 1 $tries); do
    xcrun simctl io "$UDID" screenshot --display=$d "$f-shot.png" >/dev/null 2>&1
    local cur; cur=$(md5sum < "$f-shot.png" 2>/dev/null); [ -n "$prev" ] && [ "$cur" = "$prev" ] && break; prev=$cur; [ "$i" -lt "$tries" ] && sleep 1
  done
  # A black frame (the display was not producing pixels) is shot again, up to 3 more times 3 s apart; a frame still black fails the run
  # with its name, so no gate ever rests on one. A real still is hundreds of KB: under 20 KB is black or empty.
  local k; for k in 1 2 3; do
    [ "$(wc -c < "$f-shot.png" 2>/dev/null || echo 0)" -ge 20000 ] && break
    echo "$f: frame is black or empty ($(wc -c < "$f-shot.png" 2>/dev/null || echo 0) bytes), shooting again ($k)"; sleep 3
    xcrun simctl io "$UDID" screenshot --display=$d "$f-shot.png" >/dev/null 2>&1
  done
  [ "$(wc -c < "$f-shot.png" 2>/dev/null || echo 0)" -ge 20000 ] || { echo "BLACK FRAME: $f"; FAILED="$FAILED black:$1-$2"; }
  sim-use ui --device "$UDID" > "$f-ui.txt" 2>&1; echo "$f: $(since) | $(head -1 "$f-ui.txt" | cut -c1-80) | $(grep -o 'pose: [a-z]*[^"]*' "$f-ui.txt" | head -1)"; }
# A turn left over from an open pose can keep the Closed scene in landscape-right even after "fold 0 portrait" (tour ax5 Closed
# portrait and schemes light-1 on 3909126, as c46af75 and 39d2937 found for blocked and companion): when the last fold was not
# Closed portrait, rotate the closed Duo away and back before the launch.
# bug-165: no swipe here: a swipe over the keyboard types by QuickPath (run 50191868052 typed "TV" into the query).
honestsearch_one() { launch -qaRoute add/picked/call+of+duty+modern -UIPreferredContentSizeCategoryName $1; sleep 6; snap honestsrc 3-search-row-$2
  sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "can’t get|call of duty" | head -4 | sed "s/^/honestsrc search-$2 words: /"; }
launch() { xcrun simctl terminate "$UDID" $B >/dev/null 2>&1
  [ "${LASTFOLD:-0 portrait}" = "0 portrait" ] || { fold 0 landscape-left; sleep 2; }
  fold 0 portrait; case " $* " in *" -qaOrientation "*) TURNED=1;; *) TURNED=0;; esac
  xcrun simctl launch "$UDID" $B "$@" >/dev/null; LAUNCHED="$*"; mark; sleep 8
  # Beta 8 gate: a still could catch the launch splash, because slower launches (AX5) are not drawn after 8 s. Wait up to 12 s more
  # until the outline lists a control, so the first still is of the app.
  local w; for w in 1 2 3 4 5 6; do [ "$(sim-use ui --device "$UDID" 2>/dev/null | grep -c ' Button ')" -ge 1 ] && break; sleep 2; done; }
# R-7 rails (Terry 26 Nov): shoot a sideways rail at rest, then swiped sideways. $1 = step name, $2 = egrep on the outline line that names the rail's first
# element (its #id or label); the rail's frame comes from that line, "(x,y WxH)". Left-swipe starts near the right edge of the element's row.
rail() {
  local f; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E "$2" | head -1)
  local box; box=$(echo "$f" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()x,' )
  echo "rail $1: element line: $f"
  snap rails "$1-rest"
  local x y w h; read -r x y w h <<<"$(echo "$f" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  ')"
  [ -n "${x:-}" ] || { echo "rail $1: element not found"; return; }
  local cy; cy=$(python3 -c "print(int($y+$h/2))")
  sim-use swipe --from 330,$cy --to 40,$cy --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2
  snap rails "$1-scrolled"
}
# Notification helpers (bug-079 notify, jun-alert-test-push personapush).
# The app writes what the tap delivered to Documents/qa-last-response.txt (INTERNAL). That file, not sim-use's tree, says
# whether the tap reached the app: after a relaunch the tree can still show the home screen (run 46149163927), and a retry
# then tapped inside the app.
qresp() { local c; c=$(xcrun simctl get_app_container "$UDID" $B data 2>/dev/null) && cat "$c/Documents/qa-last-response.txt" 2>/dev/null; }
qclear() { local c; c=$(xcrun simctl get_app_container "$UDID" $B data 2>/dev/null) && rm -f "$c/Documents/qa-last-response.txt"; }
banner() {
  # Three pushes at most: in each of the last two runs one push of 24 never got a tap through (a different case each time).
  local try n t; qclear; for try in 1 2 3; do
    # sim-use tracks the app it last drove; once that process is gone its tree warns "has not relaunched since it
    # disappeared" and the banner never showed in it, so taps fell back to a blind position (run 46160156530). Re-baseline
    # it so the tree is SpringBoard's (or Settings'), banner included.
    sim-use app-state --reset --device "$UDID" >/dev/null 2>&1
    xcrun simctl push "$UDID" $B "$(dirname "$0")/$1.apns" >/dev/null
    # Tap the banner by its element (#NotificationShortLookView, run 46135595243) once it shows; tap again while it is
    # still showing, up to 3 taps (a tap mid-slide was ignored, run 46154680084), never once it is gone, as the next tap
    # would land inside the app. If it never shows, one tap at the top centre.
    if sim-use tap "#NotificationShortLookView" --wait-timeout 5 --device "$UDID" >/dev/null 2>&1; then echo "banner $1 tapped"
      for t in 1 2 3; do
        for n in 1 2 3; do sleep 1; [ -n "$(qresp)" ] && break 3; done
        sim-use ui --device "$UDID" 2>/dev/null | grep -q '#NotificationShortLookView' || break
        echo "notify $1: banner still showing after tap $t"
        sim-use tap "#NotificationShortLookView" --device "$UDID" >/dev/null 2>&1
      done
    else echo "banner $1 not seen"; sim-use tap -x "${BX:-233}" -y 60 --device "$UDID" >/dev/null 2>&1; fi
    # Wait up to 12 s for the app to report the response (a cold launch is slow).
    for n in 1 2 3 4 5 6; do sleep 2; [ -n "$(qresp)" ] && break 2; done
    echo "notify $1: after try $try: $(sim-use ui --device "$UDID" 2>/dev/null | head -1)"
    echo "notify $1: banner missed on try $try"
  done
  # Give the screen time to settle and sim-use time to see the app before the still.
  for n in 1 2 3 4 5; do sim-use ui --device "$UDID" 2>/dev/null | head -2 | grep -q 'App: Playscribe' && break; sleep 1; done; sleep 3; }
# The window size from a `sim-use ui` outline, as "W H": its "App: … WxH" line, never line 1. sim-use can print an "[i] Screen
# orientation could not be confirmed" note first (flat 180 landscape-left), and that note in $((H - 40)) was an arithmetic error
# that abandoned the whole scenario loop while the job still passed (tourgate-std, run 48852964388: Book only, line 699).
appsize() { local l; l=$(grep -m1 -E 'App: .* [0-9]+x[0-9]+' <<<"$1")
  if [ -n "$l" ]; then sed -E 's/.* ([0-9]+)x([0-9]+).*/\1 \2/' <<<"$l"; else echo "${2:-400} ${3:-669}"; fi; }
sl_tap() { # what label (what: part of the button's outline line, e.g. #librarySortMenu): scroll the page until the button sits whole on screen, then tap it. Swipes run down the margin: one that starts on a menu button opens it
  local i ui h x y w hh; for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    ui=$(sim-use ui --device "$UDID" 2>/dev/null); h=$(appsize "$ui" | cut -d' ' -f2); x=""; y=""
    read -r x y w hh <<<"$(echo "$ui" | grep -F -- "$1" | head -1 | grep -o '(-\{0,1\}[0-9.]*,-\{0,1\}[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  ')"
    if [ -n "${y:-}" ] && python3 -c "import sys; sys.exit(0 if $y >= $SLTOP and $y+$hh <= $h-40 else 1)"; then
      sim-use tap -x "$(python3 -c "print(int($x+$w/2))")" -y "$(python3 -c "print(int($y+$hh/2))")" --device "$UDID" >/dev/null 2>&1; sleep 2
      echo "$s $2: tapped $1 at ($x,$y)"; return 0; fi
    sim-use swipe --from "6,$((h*80/100))" --to "6,$((h*62/100))" --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1
  done; echo "$s $2: $1 NOT FOUND"; FAILED="$FAILED $s:$2-$1"; }
# Every scenario sets LOOP_OK=1 only after its case returns. A shell error inside a scenario abandons the rest of the loop; without
# this the line after the loop saw no FAILED and exited 0, so a shoot that stopped early read as a pass.
LOOP_OK=1
for s in $SCEN; do echo "##### $s ($(( $(date +%s) - T0 )) s into the run)"
  # Once one scenario is cut for time, every later one is too (named, not silently dropped).
  [ -n "$CUT" ] && { CUT="$CUT $s"; continue; }; timeleft "${DUO_SCENARIO_S:-240}" "$s" || continue
  LOOP_OK=0; case $s in
continuity) # row 8: open game scrolled mid-update, fold 0, 90, 180, 120, 0
  launch -qaRoute gamepage/dawnwalker -qaOverlay YES
  sim-use swipe --from 233,520 --to 233,220 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2
  echo "scroll check: $(sim-use ui --device "$UDID" 2>/dev/null | grep -o "qa-page: [^\"]*" | head -1)"; snap continuity 1-closed-scrolled
  fold 90 landscape-left; snap continuity 2-a90-landscape; fold 180 landscape-left; snap continuity 3-a180
  fold 120 portrait; snap continuity 4-a120-portrait; fold 0 portrait; snap continuity 5-closed-again ;;
trailer) # row 3: reflection element + 3 taps in the upper half, portrait Tabletop
  launch -qaRoute trailer/dQw4w9WgXcQ/dawnwalker -qaOverlay YES
  fold 90 portrait; snap trailer 1-tabletop-before
  for y in 60 200 330; do sim-use tap -x 335 -y $y --device "$UDID" >/dev/null 2>&1; sleep 1; done
  snap trailer 2-tabletop-after-3-upper-taps ;;
openedge) # bug-open-library-top-edge-slice: Open portrait Library and Updates, std and AX5, at rest and mid-scroll (top and bottom edges)
  for sz in L:UICTContentSizeCategoryL AX5:$AX5; do
    launch -qaRoute library/playing -UIPreferredContentSizeCategoryName ${sz#*:}; fold 180 portrait; snap openedge "1-library-${sz%%:*}-rest"
    for k in 1 2 3; do sim-use swipe --from 233,560 --to 233,260 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1; snap openedge "2-library-${sz%%:*}-scroll$k"; done
    launch -qaRoute two-update/updates -UIPreferredContentSizeCategoryName ${sz#*:}; fold 180 portrait; snap openedge "3-updates-${sz%%:*}-rest"
    for k in 1 2; do sim-use swipe --from 233,560 --to 233,260 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1; snap openedge "4-updates-${sz%%:*}-scroll$k"; done
  done ;;
addpicked) # bug-121: Type it with a game picked and a second search typed, keyboard up, so "Add 1 game" rides the keyboard over the results; Closed, Book and Open portrait, std and AX5
  for sz in L:UICTContentSizeCategoryL AX5:$AX5; do
    n=${sz%%:*}; c=${sz#*:}
    launch -qaRoute add/picked/co -UIPreferredContentSizeCategoryName $c; sleep 9; snap addpicked "1-closed-portrait-$n"
    launch -qaRoute add/picked/co -UIPreferredContentSizeCategoryName $c; fold 120 landscape-left; sleep 9; snap addpicked "2-book-$n"
    launch -qaRoute add/picked/co -UIPreferredContentSizeCategoryName $c; fold 180 portrait; sleep 9; snap addpicked "3-open-portrait-$n"
    launch -qaRoute add/picked/co -UIPreferredContentSizeCategoryName $c; fold 90 portrait; sleep 9; snap addpicked "4-tabletop-$n"
  done ;;
addbreak|addbreak2|addorder|addorder2) # bug-235 (Jun's Aiko item 4; Iris): Add with "Taking a break" chosen. All six poses at AX5, Closed and Book at std. After each step the
  # outline gives the search field, the folded summary and the Add bar frames. Pass bar: the field is on the first screen with the
  # questions open and after they fold; the folded row "Taking a break, after getting stuck, a year or more" shows whole; the Add bar's
  # top is 8 pt or more below the summary's bottom. Iris's sign: Closed std and AX5 before and after the fold, one Book std.
  ab_check() { # step
    local ui fld sum bar h; ui=$(sim-use ui --device "$UDID" 2>/dev/null); h=$(appsize "$ui" | cut -d' ' -f2)
    fld=$(echo "$ui" | grep -E '#addSearchField' | head -1 | grep -o '(-\{0,1\}[0-9.]*,-\{0,1\}[0-9.]* [0-9.]*x[0-9.]*)' | tail -1)
    sum=$(echo "$ui" | grep -E '#playSummary ' | head -1 | grep -o '(-\{0,1\}[0-9.]*,-\{0,1\}[0-9.]* [0-9.]*x[0-9.]*)' | tail -1)
    bar=$(echo "$ui" | grep -E '#addPicked' | head -1 | grep -o '(-\{0,1\}[0-9.]*,-\{0,1\}[0-9.]* [0-9.]*x[0-9.]*)' | tail -1)
    echo "addbreak $1: screen h=$h field=$fld summary=$sum bar=$bar | $(echo "$ui" | grep -o '"Taking a break[^"]*"' | head -1)"
    python3 - "$1" "$h" "$fld" "$sum" "$bar" <<'PY' || FAILED="$FAILED addbreak:$1"
import re,sys
step,h,fld,sum_,bar=sys.argv[1:]
def f(s):
    m=re.match(r'\((-?[\d.]+),(-?[\d.]+) ([\d.]+)x([\d.]+)\)',s); return tuple(map(float,m.groups())) if m else None
F,S,B=f(fld),f(sum_),f(bar); bad=[]
if ("start" in step or "typing" in step) and (F is None or (h and F[1]+F[3]>float(h))): bad.append("search field not on screen")
import os
if "folded" in step and S is None and os.environ.get("AB_NOFOLD") != "1": bad.append("no folded summary")
# Only where they share columns: in Book the bar is on the right page and the summary on the left.
if S and B and B[0] < S[0]+S[2] and S[0] < B[0]+B[2] and B[1] < S[1]+S[3]+8 and B[1]+B[3] > S[1]: bad.append(f"Add bar top {B[1]} within 8 pt of summary bottom {S[1]+S[3]}")
print(f"addbreak {step}: {'PASS' if not bad else 'FAIL '+'; '.join(bad)}"); sys.exit(1 if bad else 0)
PY
  }
  ab_sx() { # x of the sheet's column, from the field, a chip or the Type it heading (the sheet is a side panel in Open landscape)
    local v; v=$(echo "$1" | grep -E '#addSearchField|#playchip-|#playSummary|"Type it"' | head -1 | grep -o '([0-9.]*,' | tr -d '(,'); echo "${v%.*}" | grep -E '^[0-9]+$' || echo 200; }
  ab_tap() { # id: swipe the sheet up until the element is whole on screen (60 pt clear of the bottom), then tap its centre
    local i ui l h x y w hh sx; for i in 1 2 3 4 5 6 7 8; do
      ui=$(sim-use ui --device "$UDID" 2>/dev/null); h=$(appsize "$ui" | cut -d' ' -f2)
      l=$(echo "$ui" | grep -F "#$1  (" | head -1)
      x=""; y=""; read -r x y w hh <<<"$(echo "$l" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  ')"
      # sim-use's outline can drop a real chip (bug-129 lesson): "Taking a break" sits right of "Playing now" on its row.
      if [ -z "$l" ] && [ "$1" = "playchip-Taking a break" ]; then
        l=$(echo "$ui" | grep -F "#playchip-Playing now  (" | head -1)
        read -r x y w hh <<<"$(echo "$l" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  ')"
        # At AX sizes the chips stack one per line: then it sits under "Playing now".
        if [ -n "${x:-}" ]; then
          if [ "${w%.*}" -lt 200 ]; then x=$(python3 -c "print($x+$w+8)"); else y=$(python3 -c "print($y+$hh+8)"); fi
        else # both dropped: stacked, it sits right above "Finished" (tap a 40 pt strip ending 8 pt above Finished's top)
          l=$(echo "$ui" | grep -F "#playchip-Finished  (" | head -1)
          read -r x y w hh <<<"$(echo "$l" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  ')"
          if [ -n "${x:-}" ] && [ "${w%.*}" -ge 200 ]; then y=$(python3 -c "print($y-48)"); hh=40; else l=""; x=""; y=""; fi
        fi
      fi
      if { [ -z "$l" ] && [ "$1" = addSearchField ]; } || { [ -n "${y:-}" ] && python3 -c "import sys; sys.exit(0 if $y < 100 else 1)"; }; then
        sx=$(ab_sx "$ui")
        sim-use swipe --from "$((sx+40)),$((h*4/10))" --to "$((sx+40)),$((h*7/10))" --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1; y=""; continue
      fi
      if [ -n "${y:-}" ] && python3 -c "import sys; sys.exit(0 if $y+$hh <= $h-60 and $y >= 100 else 1)"; then
        sim-use tap -x "$(python3 -c "print(int($x+$w/2))")" -y "$(python3 -c "print(int($y+$hh/2))")" --device "$UDID" >/dev/null 2>&1
        echo "addbreak tap $1 at ($x,$y) after $((i-1)) swipes"; return 0
      fi
      sx=$(ab_sx "$ui")
      # Short swipes (20% of the screen): 30% ones skipped past a chip row and down into Popular (run 52006921359).
      sim-use swipe --from "$((sx+40)),$((h*65/100))" --to "$((sx+40)),$((h*45/100))" --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1
    done; echo "addbreak tap $1: NOT FOUND"; FAILED="$FAILED addbreak-tap:$1"; }
  ab_top() { # scroll the sheet back until the summary or the field shows; never swipe once either does (a swipe down at the top
    # dismissed the Closed landscape sheet, run 51999662512). Short swipes from the middle.
    local i ui h sx; for i in 1 2 3 4; do ui=$(sim-use ui --device "$UDID" 2>/dev/null); h=$(appsize "$ui" | cut -d' ' -f2)
      echo "$ui" | grep -Eq '#playSummary |#addSearchField' && return 0
      sx=$(ab_sx "$ui")
      sim-use swipe --from "$((sx+40)),$((h*4/10))" --to "$((sx+40)),$((h*6/10))" --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1; done; }
  ab_reach() { # step id: with a game picked (Add bar up), scroll until the chip sits whole above the bar, then tap it (Jun: the bar
    # covered the stop dates). PASS only if it got clear of the bar; scrolls both ways.
    local i ui h l x y w hh bt dir=up; for i in 1 2 3 4 5 6 7 8 9 10; do
      ui=$(sim-use ui --device "$UDID" 2>/dev/null); h=$(appsize "$ui" | cut -d' ' -f2)
      bt=$(echo "$ui" | grep -F '#addPicked' | head -1 | grep -o '([0-9.-]*,[0-9.-]* ' | tail -1 | cut -d, -f2 | tr -d ' ')
      l=$(echo "$ui" | grep -F "#$2  (" | head -1); x=""; y=""
      read -r x y w hh <<<"$(echo "$l" | grep -o '(-\{0,1\}[0-9.]*,-\{0,1\}[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  ')"
      if [ -n "${y:-}" ] && [ -n "${bt:-}" ] && python3 -c "import sys; sys.exit(0 if $y >= 100 and $y+$hh <= $bt-4 else 1)"; then
        sim-use tap -x "$(python3 -c "print(int($x+$w/2))")" -y "$(python3 -c "print(int($y+$hh/2))")" --device "$UDID" >/dev/null 2>&1; sleep 2
        snap addbreak "$1"; echo "addbreak $1: PASS $2 at y $y..$(python3 -c "print($y+$hh)") clear of the Add bar (top $bt) after $((i-1)) swipes"; return 0; fi
      [ -n "${y:-}" ] && python3 -c "import sys; sys.exit(0 if $y < 100 else 1)" && dir=down
      sx=$(ab_sx "$ui")
      if [ $dir = up ]; then sim-use swipe --from "$((sx+40)),$((h*6/10))" --to "$((sx+40)),$((h*45/100))" --duration 0.6 --device "$UDID" >/dev/null 2>&1
      else sim-use swipe --from "$((sx+40)),$((h*45/100))" --to "$((sx+40)),$((h*55/100))" --duration 0.6 --device "$UDID" >/dev/null 2>&1; fi; sleep 1
    done; snap addbreak "$1"; echo "addbreak $1: FAIL $2 never whole above the Add bar (bar top ${bt:-none}, chip ${y:-not listed})"; FAILED="$FAILED addbreak-reach:$1"; }
  ab_run() { # name size fold-angle orientation (fold after launch)
    launch -qaRoute add/type -UIPreferredContentSizeCategoryName $2; sleep 5
    if [ "$3" != 0 ] || [ "$4" != portrait ]; then fold "$3" "$4"; sleep 6; fi
    snap addbreak "$1-0-start"; ab_check "$1-0-start"
    ab_tap "playchip-Taking a break"; sleep 2
    ab_tap "playchip-Got stuck or found it too hard"; sleep 2
    snap addbreak "$1-1-open"; ab_check "$1-1-open"
    ab_tap "playchip-A year or more"; sleep 2
    ab_top; snap addbreak "$1-2-folded"; ab_check "$1-2-folded"
    ab_tap addRow; sleep 3
    snap addbreak "$1-3-folded-picked"; ab_check "$1-3-folded-picked"
    # Unfolded (addorder): every stop date reachable above the Add bar with a game picked; the last one is the hardest.
    if [ "${AB_NOFOLD:-}" = 1 ] && [ "$3" != 90 ]; then ab_reach "$1-3b-reach-last" "playchip-A year or more"; fi
    # Typing: the field leads with the keyboard up (bug-163 puts the questions aside while typing). Tabletop has no field.
    if [ "$3" != 90 ]; then
      ab_tap addSearchField; sleep 3; sim-use type "zelda" --device "$UDID" >/dev/null 2>&1; sleep 3
      snap addbreak "$1-4-typing"; ab_check "$1-4-typing"
    fi
    # Sam (bug-223 fallback facts): with the keyboard down and text typed, one tap on the field brings it back and keeps the text.
    # Tabletop puts the keyboard down by design (#973) and unfolding leaves it down; then one tap.
    if [ "$1" = closed-std ]; then
      fold 90 portrait; sleep 6; fold 0 portrait; sleep 8
      echo "addbreak $1-5-down: $(sim-use ui --device "$UDID" 2>/dev/null | grep -o 'addstate [^"]*' | head -1)"
      ab_tap addSearchField; sleep 4
      local st; st=$(sim-use ui --device "$UDID" 2>/dev/null | grep -o 'addstate [^"]*' | head -1)
      snap addbreak "$1-6-one-tap"; echo "addbreak $1-6-one-tap: $st"
      case "$st" in *"kb=0"*|"") echo "addbreak $1-6-one-tap: FAIL keyboard not back after one tap"; FAILED="$FAILED addbreak:one-tap";;
        *"q=5"*) echo "addbreak $1-6-one-tap: PASS keyboard back, text kept";;
        *) echo "addbreak $1-6-one-tap: FAIL text not kept"; FAILED="$FAILED addbreak:one-tap-text";; esac
    fi
    if [ "$3" != 0 ] || [ "$4" != portrait ]; then fold 0 portrait; fi
  }
  # Six poses at AX5 (Terry: a finding is fixed in all six or not fixed), std where the layout differs (Closed, Book). Two dispatches
  # to stay inside the 60 min job limit: addbreak (Iris's sign set and the one-tap check) or addbreak2 (the other AX5 poses).
  # addorder (bug-235 smaller step, Nadia): search leads, the answers stay unfolded; same steps, no folded-summary check.
  case "$s" in addorder) export AB_NOFOLD=1; s=addbreak;; addorder2) export AB_NOFOLD=1; s=addbreak2;; esac
  if [ "$s" = addbreak ]; then
    # closed-std last: its one-tap check folds to Tabletop, and a failed Tabletop fold ends the run (twice: 51986240110, 52006921359).
    ab_run book-std UICTContentSizeCategoryL 120 landscape-left
    ab_run closed-ax5 $AX5 0 portrait
    ab_run closed-std UICTContentSizeCategoryL 0 portrait
  else
    ab_run closedland-ax5 $AX5 0 landscape-right
    ab_run book-ax5 $AX5 120 landscape-left
    ab_run openland-ax5 $AX5 180 landscape-left
    ab_run openport-ax5 $AX5 180 portrait
    ab_run tabletop-ax5 $AX5 90 portrait
  fi ;;

tabax) # bug-tabletop-ax5-add-panel-no-results (Iris spec): Tabletop Add panel, L and AX5, one game picked (route add/picked/co: keyboard up). Pass bar (written first): (1) keyboard up at AX5: pinned Back and Close, then the first result's top shows (an addRow frame whose top is inside the sheet, above the sheet bottom) and its title is readable; (2) a swipe up dismisses the keyboard, then at least one addRow frame lies WHOLE between the pinned row and the Add bar; (3) after tapping letter C the results header leads; (4) swiping down shows the menu, Search and the strip whole. Frames of addRow, addPicked, back, close, letters printed per step.
  for sz in L:UICTContentSizeCategoryL AX5:$AX5; do
    n=${sz%%:*}; c=${sz#*:}
    fr() { echo "tabax $n $1 frames: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'addRow|addPicked|#back|#close|letter-C|Add as' | cut -c1-110 | head -8 | tr '\n' '|')"; }
    launch -qaRoute add/picked/co -UIPreferredContentSizeCategoryName $c; fold 90 portrait; sleep 9; snap tabax "$n-1-keyboard-up"; fr keyboard-up
    sim-use swipe --from 300,590 --to 300,540 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 3; snap tabax "$n-2-keyboard-down"; fr keyboard-down
    sim-use tap "#letter-C" --wait-timeout 4 --device "$UDID" >/dev/null 2>&1; sleep 3; snap tabax "$n-3-letter-C"; fr letter-C
    sim-use swipe --from 300,600 --to 300,860 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap tabax "$n-4-scrolled-up"; fr scrolled-up
  done ;;
bookaxadd) # imp-book-add-sheet-ax-width (Iris spec design/book-add-sheet-ax/spec.md): Book Add sheet at L, AX1 and AX5, one game picked (route add/picked/co: keyboard up). Pass bar (written first): (1) AX: the search field and Back/Close frames lie LEFT of the division band, addRow and addPicked lie RIGHT of it, nothing crosses it; (2) AX5 keyboard up: one addRow frame whole above the Add bar (print the numbers: row top, row bottom, bar top); (3) keyboard down after a swipe on the results: two addRow frames whole; (4) std (L): frames identical to main (field and rows on the right page only, no left page).
  for sz in L:UICTContentSizeCategoryL AX1:UICTContentSizeCategoryAccessibilityM AX5:$AX5; do
    n=${sz%%:*}; c=${sz#*:}
    fr() { echo "bookaxadd $n $1 frames: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'addRow|addPicked|#back|#close|addSearchField|Add as|division|keyboard' | cut -c1-120 | head -12 | tr '\n' '|')"; }
    launch -qaRoute add/picked/co -UIPreferredContentSizeCategoryName $c; fold 120 landscape-left; sleep 9; snap bookaxadd "$n-1-keyboard-up"; fr keyboard-up
    row=$(sim-use ui --device "$UDID" 2>/dev/null | python3 -c 'import re,sys
t=sys.stdin.read(); r=re.search(r"#addRow\s+\(([0-9.]+),([0-9.]+) ([0-9.]+)x([0-9.]+)\)",t)
print("%d,%d"%(float(r[1])+float(r[3])/2,float(r[2])+min(float(r[4]),120)/2) if r else "none")' 2>/dev/null)
    echo "bookaxadd $n swipe point: $row"
    if [ "$row" != none ] && [ -n "$row" ]; then x=${row%,*}; y=${row#*,}; sim-use swipe --from $x,$((y+40)) --to $x,$((y-10)) --duration 0.5 --device "$UDID" >/dev/null 2>&1; fi
    sleep 3; snap bookaxadd "$n-2-after-swipe-keyboard-still-up"; fr after-swipe
  done
  # Quinn on #959: the still the earlier "keyboard-down" and "nothing-typed" shots never gave: the Book left page with an EMPTY field and the keyboard really down, at AX5 and std. Route: the method chooser, tap Type it, then a tap on the empty strip between Back and Close (outside tap puts the keyboard away). Frames printed with the keyboard up and then down; a still whose outline has no keyboard row and an empty field is the one to read.
  for sz in AX5:$AX5 L:UICTContentSizeCategoryL; do
    n=${sz%%:*}; c=${sz#*:}
    launch -qaRoute add -UIPreferredContentSizeCategoryName $c; fold 120 landscape-left; sleep 6
    # run 49028417610: tapping by the label "Type it" matched nothing (the row's label is "Type it, search by name"), so the chooser stayed. Tap the row by its frame, and print the line it came from.
    tl=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button.*"Type it' | head -1); echo "bookaxadd $n type-it row: $tl"
    tp=$(echo "$tl" | python3 -c 'import re,sys
m=re.search(r"\(([0-9.]+),([0-9.]+) ([0-9.]+)x([0-9.]+)\)",sys.stdin.read())
print("%d,%d"%(float(m[1])+float(m[3])/2,float(m[2])+min(float(m[4]),80)/2) if m else "none")' 2>/dev/null)
    [ "$tp" != none ] && [ -n "$tp" ] && sim-use tap -x ${tp%,*} -y ${tp#*,} --device "$UDID" >/dev/null 2>&1; sleep 4; snap bookaxadd "$n-3-empty-typeit"
    sim-use tap -x 250 -y 20 --device "$UDID" >/dev/null 2>&1; sleep 3; snap bookaxadd "$n-4-empty-keyboard-down"
    echo "bookaxadd $n empty keyboard-down frames: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'addRow|#back|#close|addSearchField|Say it|photo|camera' | cut -c1-120 | head -10 | tr '\n' '|')"
  done ;;
addrowtap) # bug-add-bar (Quinn): at Book AX5 one result row is taller than the space above the "Add 1 game" bar. A tap on its visible part must toggle that row ("Add 1 game" becomes "Add 2 games"), and the whole name must be readable once the keyboard is down. Run 1: keyboard fresh. Run 2: keyboard already up from run 1 (as in addpicked).
  for run in fresh warm; do
    launch -qaRoute add/picked/co -UIPreferredContentSizeCategoryName $AX5; fold 120 landscape-left; sleep 9
    ui=$(sim-use ui --device "$UDID" 2>/dev/null); echo "addrowtap $run pose: $(echo "$ui" | grep -o 'pose: [a-z]*' | head -1) $(echo "$ui" | head -1 | cut -c1-80)"
    echo "addrowtap $run before: $(echo "$ui" | grep -E 'addPicked|addRow|addSearchField' | cut -c1-150 | tr '\n' '|')"
    pt=$(echo "$ui" | python3 -c 'import re,sys
t=sys.stdin.read()
r=re.search(r"#addRow\s+\(([0-9.]+),([0-9.]+) ([0-9.]+)x([0-9.]+)\)",t); b=re.search(r"#addPicked\s+\(([0-9.]+),([0-9.]+) ([0-9.]+)x([0-9.]+)\)",t)
if r and b:
  x=float(r[1])+float(r[3])/2; y0=float(r[2]); yb=float(b[2])
  print("%d,%d"%(x,(y0+min(yb,y0+200))/2) if y0<yb-20 else "none")
else: print("none")' 2>/dev/null); echo "addrowtap $run tap point: $pt"
    snap addrowtap "1-$run-before"
    [ "$pt" != none ] && [ -n "$pt" ] && sim-use tap -x ${pt%,*} -y ${pt#*,} --device "$UDID" >/dev/null 2>&1; sleep 2; snap addrowtap "2-$run-after-tap"
    echo "addrowtap $run after: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'addPicked|addRow' | cut -c1-150 | tr '\n' '|')"
  done ;;
covercap) # imp-cover-measure-controls-bottom: the Closed portrait front cover at std, AX1 to AX5 (the caption steps down only where it collides with the top controls)
  for sz in L:UICTContentSizeCategoryL AX1:UICTContentSizeCategoryAccessibilityM AX2:UICTContentSizeCategoryAccessibilityL AX3:UICTContentSizeCategoryAccessibilityXL AX4:UICTContentSizeCategoryAccessibilityXXL AX5:$AX5; do
    launch -qaRoute library/playing -UIPreferredContentSizeCategoryName ${sz#*:}; snap covercap "1-closed-portrait-${sz%%:*}"
    launch -qaRoute library/playing -qaOverlay YES -UIPreferredContentSizeCategoryName ${sz#*:}; snap covercap "2-closed-portrait-${sz%%:*}-overlay"
  done
  # the widest caption: Star Wars: Galactic Racer (a long name) at AX3 to AX5
  for sz in AX3:UICTContentSizeCategoryAccessibilityXL AX4:UICTContentSizeCategoryAccessibilityXXL AX5:$AX5; do
    launch -qaRoute hero-art/381248 -UIPreferredContentSizeCategoryName ${sz#*:}; snap covercap "3-galacticracer-${sz%%:*}"
  done ;;
navtitle) # bug-update-navtitle-midword-ax5: the update page with a very long patch name at AX5, Closed and Open portrait; the bar carries no title, so nothing is cut mid-word
  launch -qaRoute long-title/dawnwalker -UIPreferredContentSizeCategoryName $AX5; sleep 4; snap navtitle 1-closed-ax5
  launch -qaRoute long-title/dawnwalker -UIPreferredContentSizeCategoryName $AX5; fold 180 portrait; sleep 4; snap navtitle 2-open-portrait-ax5 ;;
newserr) # bug-book-news-error-midword-ax5: a game's News section with every news load failing (its "Couldn't load news" line) in Book and Open landscape at AX5 and std; no word may break across lines
  for sz in L:UICTContentSizeCategoryL AX5:$AX5; do
    launch -qaRoute news-error/dawnwalker -UIPreferredContentSizeCategoryName ${sz#*:}; fold 120 landscape-left; sleep 6; snap newserr "1-book-${sz%%:*}"
    launch -qaRoute news-error/dawnwalker -UIPreferredContentSizeCategoryName ${sz#*:}; fold 180 landscape-left; sleep 6; snap newserr "2-open-landscape-${sz%%:*}"
  done ;;
bookmore) # bug-book-more-menu-no-swap-sides: the game page's More menu in Book and Open landscape (Swap sides belongs after Share, D-10) and in Closed (no Swap sides)
  launch -qaRoute gamepage/dawnwalker; fold 120 landscape-left; sleep 5
  echo "tap More: $(sim-use tap "#rail.more" --wait-timeout 5 --device "$UDID" 2>&1 | head -2)"; sleep 2; snap bookmore 1-book-more
  launch -qaRoute gamepage/dawnwalker; fold 180 landscape-left; sleep 5
  echo "tap More: $(sim-use tap "#rail.more" --wait-timeout 5 --device "$UDID" 2>&1 | head -2)"; sleep 2; snap bookmore 2-open-landscape-more
  launch -qaRoute gamepage/dawnwalker; sleep 4
  echo "tap More: $(sim-use tap "#rail.more" --wait-timeout 5 --device "$UDID" 2>&1 | head -2)"; sleep 2; snap bookmore 3-closed-more ;;
closedax5) # row 1: Closed outer landscape at AX5
  launch -qaRoute library/playing -qaOrientation landscape -qaOverlay YES -UIPreferredContentSizeCategoryName $AX5
  snap closedax5 1-closed-landscape-ax5
  scroll_end 339,380 339,60 landscape; snap closedax5 1b-closed-landscape-ax5-scrolled-end
  launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $AX5; snap closedax5 2-closed-portrait-ax5
  scroll_end 233,560 233,120 portrait; snap closedax5 2b-closed-portrait-ax5-scrolled-end ;;
continuity3) # row 8 repeat x3: scrolled Closed, fold flat, fold closed; position logged each step
  for run in 1 2 3; do
    launch -qaRoute gamepage/dawnwalker -qaOverlay YES
    sim-use swipe --from 233,520 --to 233,220 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; state "run$run closed-scrolled"
    fold 180 portrait; state "run$run flat"; snap continuity3 run$run-flat
    fold 0 portrait; state "run$run closed-again"; snap continuity3 run$run-closed-again
  done ;;
portraitfold) # row 8 variant: Closed portrait scrolled, open 180 portrait, close 0 portrait; no Tabletop step, no landscape
  launch -qaRoute gamepage/dawnwalker -qaOverlay YES
  sim-use swipe --from 233,520 --to 233,220 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; state closed-scrolled; snap portraitfold 1-closed-scrolled
  fold 180 portrait; state open-180-portrait; snap portraitfold 2-open-180-portrait
  fold 0 portrait; state closed-again; snap portraitfold 3-closed-again ;;
ax5landscape) # row 1 repeat: alternate swipe origin, then try to reach "Turn on alerts" by label; trees before and after
  launch -qaRoute library/playing -qaOrientation landscape -qaOverlay YES -UIPreferredContentSizeCategoryName $AX5
  snap ax5landscape 1-before
  for i in 1 2 3 4 5 6; do sim-use swipe --from 300,380 --to 300,100 --duration 0.5 --device "$UDID" >/dev/null 2>&1; done; sleep 2
  snap ax5landscape 2-after-6-swipes
  echo "tap by label: $(sim-use tap --label "Turn on alerts" --device "$UDID" 2>&1 | head -3)"; sleep 2
  snap ax5landscape 3-after-label-tap
  for i in 1 2 3 4 5 6; do sim-use swipe --from 300,100 --to 300,380 --duration 0.5 --device "$UDID" >/dev/null 2>&1; done; sleep 2
  snap ax5landscape 4-scrolled-back-up-to-alerts-card ;;
alertscard) # row 1: Closed landscape AX5, scroll by element until "Turn on alerts" and "Not now" are whole on screen, then shoot
  launch -qaRoute library/playing -qaOrientation landscape -qaOverlay YES -UIPreferredContentSizeCategoryName $AX5
  snap alertscard 1-before
  read -r _ H <<<"$(appsize "$(sim-use ui --device "$UDID" 2>/dev/null)" 400 678)"
  for i in $(seq 1 25); do
    ui=$(sim-use ui --device "$UDID" 2>/dev/null)
    verdict=$(echo "$ui" | python3 -c '
import re,sys
H=int(sys.argv[1]); t=sys.stdin.read(); r={}
for n in ("Turn on alerts","Not now"):
    m=re.search(r"Button  \""+n+r"\".*?\((-?\d+),(-?\d+) (\d+)x(\d+)\)",t)
    r[n]=(int(m.group(2)),int(m.group(2))+int(m.group(4))) if m else None
if all(r.values()) and all(a>=0 and b<=H for a,b in r.values()): print("whole")
elif any(v and v[0]<0 for v in r.values()): print("up")
else: print("down")' "${H:-466}")
    echo "alertscard step $i: $verdict (window ${H:-466})"
    [ "$verdict" = whole ] && break
    if [ "$verdict" = up ]; then sim-use swipe --from 300,100 --to 300,300 --duration 0.5 --device "$UDID" >/dev/null 2>&1
    else sim-use swipe --from 300,300 --to 300,150 --duration 0.5 --device "$UDID" >/dev/null 2>&1; fi; sleep 1
  done
  snap alertscard 2-alerts-card; echo "$ui" | grep -E "Turn on alerts|Not now" ;;
pageleads) # bug-320, bug-340: a game's page opens on its list's first row, with the live feed. Expedition 33 (305152, a likely row older than a
  # confirmed one) in four poses at std, Closed and Book at AX5; Elden Ring (119133) and the PC-only Mortal Kombat 11 (112916) in Open sideways.
  pl() { local n=$1 id=$2 z=$3; shift 3
    launch -qaRoute add-via-search/$id -UIPreferredContentSizeCategoryName $z; sleep 8; [ $# -gt 0 ] && fold "$@"; sleep 20
    echo "pageleads $n: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E '#releaseTitle|#ps5Status|seen on PC|#timeline|PC only|Updates so far' | cut -c1-140 | tr '\n' ';')"
    snap pageleads "$n"; }
  L=UICTContentSizeCategoryL
  pl 305152-closed-std 305152 $L
  pl 305152-open-std 305152 $L 180 landscape-left
  pl 305152-book-std 305152 $L 120 landscape-left
  pl 305152-tabletop-std 305152 $L 90 portrait
  pl 305152-book-ax5 305152 $AX5 120 landscape-left
  pl 305152-closed-ax5 305152 $AX5
  pl 119133-open-std 119133 $L 180 landscape-left
  pl 112916-open-std 112916 $L 180 landscape-left
  # The Division 2 (90099): PC updates lead, more than a year newer than its last PS5 row.
  pl 90099-open-std 90099 $L 180 landscape-left
  pl 90099-closed-std 90099 $L
  pl 90099-closed-ax5 90099 $AX5
  pl 90099-book-ax5 90099 $AX5 120 landscape-left ;;
tt) # Tabletop/Open shots with an assertion: TT_ROUTE, TT_STEPS ("angle:orientation ..."), TT_AX5 (yes|no); pose line and tree per step
  extra=(); [ "${TT_AX5:-no}" = yes ] && extra=(-UIPreferredContentSizeCategoryName $AX5)
  launch -qaRoute "${TT_ROUTE:-library/playing}" -qaOverlay YES ${extra[@]+"${extra[@]}"}
  for st in ${TT_STEPS:-90:portrait}; do
    a=${st%%:*}; o=${st#*:}; fold "$a" "$o"
    snap tt "a$a-$o-$([ "${TT_AX5:-no}" = yes ] && echo ax5 || echo std)-first"
    if [ "$o" = portrait ]; then scroll_end 300,820 300,520 "a$a-$o"; else scroll_end 300,560 300,200 "a$a-$o"; fi; snap tt "a$a-$o-$([ "${TT_AX5:-no}" = yes ] && echo ax5 || echo std)-end"
  done ;;
removemenu) # s-06-remove-row-ax5-wrap + r060-version-chip-spoken: the game's status menu open (Remove row) at AX5 in Closed portrait, Closed landscape and Tabletop; the deck outline carries the spoken chip label
  tapRail() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#rail.$1" | head -1 | grep -o '([0-9.,]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && { echo "no #rail.$1"; return 1; }
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 2; }
  launch -qaRoute two-update -UIPreferredContentSizeCategoryName $AX5; snap removemenu 0-deck-chips-closed-portrait-AX5
  launch -qaRoute gamepage/dawnwalker -qaOrientation portrait -UIPreferredContentSizeCategoryName $AX5; tapRail status; snap removemenu 1-closed-portrait-AX5
  sim-use swipe --from 200,500 --to 200,200 --device "$UDID" >/dev/null 2>&1; sleep 2; snap removemenu 1b-closed-portrait-AX5-scrolled-to-remove
  launch -qaRoute gamepage/dawnwalker -qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5; tapRail status; snap removemenu 2-closed-landscape-AX5
  launch -qaRoute gamepage/dawnwalker -qaOrientation portrait -UIPreferredContentSizeCategoryName $AX5; fold 90 portrait; tapRail status; snap removemenu 3-tabletop-AX5 ;;
lane) # AX/VoiceOver lane (0.6.0): LANE_ROUTES (space list of -qaRoute values), each at AX5 in Closed portrait, Closed landscape and Tabletop;
  # first screen then scrolled to the end, so a baseline on main and the PR share one matrix. LANE_AX (AX5|std) picks the text size.
  size=$AX5; [ "${LANE_AX:-AX5}" = std ] && size=UICTContentSizeCategoryL
  for r in ${LANE_ROUTES:-library/playing}; do n=$(echo "$r" | tr '/' '_')
    launch -qaRoute "$r" -qaOrientation portrait -UIPreferredContentSizeCategoryName $size; snap lane "$n-1-closed-portrait"
    [ "${LANE_SCROLL:-no}" = yes ] && { scroll_end 233,560 233,120 portrait; snap lane "$n-1b-closed-portrait-end"; }
    launch -qaRoute "$r" -qaOrientation landscape -UIPreferredContentSizeCategoryName $size; snap lane "$n-2-closed-landscape"
    [ "${LANE_SCROLL:-no}" = yes ] && { scroll_end 339,380 339,60 landscape; snap lane "$n-2b-closed-landscape-end"; }
    launch -qaRoute "$r" -qaOrientation portrait -UIPreferredContentSizeCategoryName $size; fold 90 portrait; snap lane "$n-3-tabletop"
    [ "${LANE_SCROLL:-no}" = yes ] && { scroll_end 300,900 300,520 tabletop; snap lane "$n-3b-tabletop-end"; }
  done ;;
glance) # companion-igdb-base-b: Companion's At a glance in six poses, std and AX5, with all four facts and with Modes only (-qaCompanionFacts all|modes)
  for v in all modes; do for sz in std AX5; do
    size=UICTContentSizeCategoryL; [ $sz = AX5 ] && size=$AX5
    open() { launch -qaRoute companion-tips/dawnwalker -qaCompanionFacts $v -UIPreferredContentSizeCategoryName $size "$@"; }
    n="$v-$sz"
    open; snap glance "$n-1-closed-portrait"
    open -qaOrientation landscape; snap glance "$n-2-closed-landscape"
    open; fold 90 portrait; snap glance "$n-3-tabletop"
    # Tabletop's lower panel carries the block (the stage cannot scroll): the top of its scroll, then its end, so every row is shown
    sim-use swipe --from 233,420 --to 233,640 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1; snap glance "$n-3b-tabletop-top"
    # one 200 pt step at a time, so every row (Modes, Franchise, Themes at AX5) shows in some still, then the end
    for k in 1 2 3 4; do sim-use swipe --from 233,640 --to 233,440 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1; snap glance "$n-3c-tabletop-step$k"; done
    scroll_end 233,640 233,420 "glance $n tabletop"; snap glance "$n-3d-tabletop-end"
    open; fold 90 landscape-left; snap glance "$n-4-book"
    open; fold 180 landscape-left; snap glance "$n-5-open-landscape"
    open; fold 180 portrait; snap glance "$n-6-open-portrait"
  done; done ;;
axchips) # bug-closed-landscape-ax5-no-games + r060-filter-pills-grid-ax5: overlay off, first screen then scrolled (chips in view)
  for ax in AX3:UICTContentSizeCategoryAccessibilityL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
    launch -qaRoute library/playing -qaOrientation landscape -UIPreferredContentSizeCategoryName $c
    snap axchips 1-closed-landscape-$n
    sim-use swipe --from 233,450 --to 233,150 --device "$UDID" >/dev/null 2>&1; sleep 2; snap axchips 2-closed-landscape-$n-scrolled
    sim-use swipe --from 233,450 --to 233,150 --device "$UDID" >/dev/null 2>&1; sleep 2; snap axchips 2b-closed-landscape-$n-scrolled-more
    for k in $(seq 1 16); do sim-use swipe --from 233,450 --to 233,100 --device "$UDID" >/dev/null 2>&1; sleep 1
      [ $((k % 3)) = 0 ] && snap axchips 2c-closed-landscape-$n-swipe$k; done
    sleep 1; snap axchips 2c-closed-landscape-$n-end
  done
  launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $AX5; snap axchips 3-closed-portrait-AX5
  sim-use swipe --from 233,560 --to 233,160 --device "$UDID" >/dev/null 2>&1; sleep 2; snap axchips 4-closed-portrait-AX5-scrolled
  launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $AX5; fold 90 portrait; snap axchips 5-tabletop-AX5
  sim-use swipe --from 335,880 --to 335,560 --device "$UDID" >/dev/null 2>&1; sleep 2; snap axchips 6-tabletop-AX5-scrolled ;;
deckwide) # bug-deck-card-closed-landscape-ax5-dots-order: the deck card in Closed landscape std/AX3/AX5 and Closed portrait AX5
  for ax in std:UICTContentSizeCategoryL AX3:UICTContentSizeCategoryAccessibilityL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
    launch -qaRoute library/playing -qaOrientation landscape -UIPreferredContentSizeCategoryName $c
    snap deckwide 1-closed-landscape-$n
    for k in 1 2 3 4 5 6 7 8; do sim-use swipe --from 233,300 --to 233,100 --device "$UDID" >/dev/null 2>&1; sleep 1
      [ $((k % 2)) = 0 ] && snap deckwide 2-closed-landscape-$n-swipe$k; done
  done
  launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $AX5; snap deckwide 3-closed-portrait-AX5 ;;
herolong) # r054-closed-ax5-hero-headline-4-lines: the longest Dawnwalker headline leads the deck, at rest, in Closed portrait, Closed landscape and Tabletop at AX5 (then Closed portrait std)
  for ax in AX5:$AX5 std:UICTContentSizeCategoryL; do n=${ax%%:*}; c=${ax#*:}
    launch -qaRoute long-hero/dawnwalker -qaOrientation portrait -UIPreferredContentSizeCategoryName $c; snap herolong 1-closed-portrait-$n
    [ "$n" = AX5 ] || continue
    launch -qaRoute long-hero/dawnwalker -qaOrientation landscape -UIPreferredContentSizeCategoryName $c; snap herolong 2-closed-landscape-$n
    for k in 1 2 3 4; do sim-use swipe --from 339,380 --to 339,150 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap herolong 2$k-closed-landscape-$n-scrolled$k; done
    launch -qaRoute long-hero/dawnwalker -qaOrientation portrait -UIPreferredContentSizeCategoryName $c; fold 90 portrait; snap herolong 3-tabletop-$n
  done ;;
heroswipe) # r054-closed-ax5-hero-headline-4-lines: every hero card in Closed portrait, AX5 then std (J-5d); horizontal swipes on the deck
  for ax in AX5:$AX5 std:UICTContentSizeCategoryL; do n=${ax%%:*}; c=${ax#*:}
    launch -qaRoute ${HERO_ROUTE:-many-updates} -qaOrientation portrait -UIPreferredContentSizeCategoryName $c
    snap heroswipe 0-closed-portrait-$n
    for k in 1 2 3 4 5; do sim-use swipe --from 340,280 --to 40,280 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap heroswipe $k-closed-portrait-$n; done
  done ;;
switchax) # bug-playing-upcoming-switch-ax5-small: switch + filter chips, each state, light and dark; Closed landscape AX5; Tabletop AX5
  for ap in light dark; do for t in playing upcoming; do
    launch -qaRoute library/$t -qaAppearance $ap -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; snap switchax 1-closed-portrait-std-$ap-$t
    launch -qaRoute library/$t -qaAppearance $ap -UIPreferredContentSizeCategoryName $AX5; snap switchax 2-closed-portrait-AX5-$ap-$t
    if [ $t = playing ]; then for k in 1 2 3; do sim-use swipe --from 233,560 --to 233,160 --device "$UDID" >/dev/null 2>&1; sleep 1; done
      sleep 1; snap switchax 2b-closed-portrait-AX5-$ap-chips; fi
  done; done
  for t in playing upcoming; do
    launch -qaRoute library/$t -qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5; snap switchax 3-closed-landscape-AX5-$t
    launch -qaRoute library/$t -UIPreferredContentSizeCategoryName $AX5; fold 90 portrait; snap switchax 4-tabletop-AX5-$t
    sim-use swipe --from 335,880 --to 335,620 --device "$UDID" >/dev/null 2>&1; sleep 2; snap switchax 4b-tabletop-AX5-$t-scrolled
  done
  # A real tap on the chip (Closed portrait AX5): Playing, then Upcoming by label.
  launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $AX5
  echo "tap Upcoming: $(sim-use tap --label "Upcoming" --device "$UDID" 2>&1 | head -2)"; sleep 2; snap switchax 5-closed-portrait-AX5-tapped-upcoming ;;
clockpale) # bug-137 (Jun, beta 3): the clock and Wi-Fi go white on a pale page. Three places: the Add sheet opened from the Library (Closed),
  # the Closed Library just after the cover scrolled away, and an update opened in Closed then folded flat. Each step also prints the app's "tone:" log (art frames and the light/dark decision).
  tonelog() { xcrun simctl spawn "$UDID" log show --last 10m --info --style compact --predicate 'subsystem == "co.codeconnectors.playscribe" AND category == "tone"' 2>/dev/null | grep 'tone:' | sed "s/^/clockpale $1: /" | tail -${2:-6}; }
  (xcrun simctl spawn "$UDID" log stream --level info --style compact --predicate 'subsystem == "co.codeconnectors.playscribe" AND category == "tone"' > /tmp/tone-stream.log 2>&1 &) ; sleep 1
  launch -qaToneLog YES -qaRoute library/playing; sleep 3; snap clockpale 0-closed-library; tonelog 0-library
  launch -qaToneLog YES -qaRoute add; sleep 4; snap clockpale 1-closed-add-sheet; tonelog 1-add-sheet
  launch -qaToneLog YES -qaRoute library/playing; sleep 3; for k in 1 2; do sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1; done; sleep 2; snap clockpale 2-closed-library-cover-away; tonelog 2-cover-away
  launch -qaToneLog YES -qaRoute release/dawnwalker/dawnwalker@1.1; sleep 3; snap clockpale 3a-closed-update; tonelog 3a-update
  fold 180 portrait; sleep 4; snap clockpale 3b-open-update; tonelog 3b-flat 12; echo "clockpale stream lines: $(grep -c 'tone:' /tmp/tone-stream.log)"; grep 'tone:' /tmp/tone-stream.log | tail -14 | sed 's/^/clockpale stream: /'; pkill -f 'log stream' || true
  # bug-137b (Quinn, 13 Dec): Tabletop Library on a fresh launch and after a fold: the clock must read dark on the cream band.
  launch -qaToneLog YES -qaRoute library/playing; fold 90 portrait; sleep 1; snap clockpale 4a-tabletop-library-first; tonelog 4a-tt-first 8
  sleep 5; snap clockpale 4b-tabletop-library-settled; tonelog 4b-tt-settled 8
  fold 180 portrait; sleep 3; fold 90 portrait; sleep 2; snap clockpale 4c-tabletop-library-after-fold; tonelog 4c-tt-after-fold 8
  # bug-147 (Jun, beta 4): the Closed clock over a game page's art (dark art: dawnwalker; bright art: minecraft), and the Library clock while the cover leaves.
  launch -qaToneLog YES -qaRoute gamepage/dawnwalker; sleep 4; snap clockpale 5a-closed-gamepage-dark-art; tonelog 5a-gp-dark 4
  launch -qaToneLog YES -qaRoute gamepage/minecraft; sleep 4; snap clockpale 5b-closed-gamepage-bright-art; tonelog 5b-gp-bright 4
  (xcrun simctl spawn "$UDID" log stream --level info --style compact --predicate 'subsystem == "co.codeconnectors.playscribe" AND category == "tone"' > /tmp/tone5c.log 2>&1 &) ; sleep 1
  launch -qaToneLog YES -qaRoute library/playing; sleep 3; (sim-use swipe --from 233,560 --to 233,230 --duration 3 --device "$UDID" >/dev/null 2>&1 &); for k in 1 2 3 4 5 6; do snap clockpale 5c-closed-library-leaving-$k; done; sleep 2; pkill -f 'log stream' || true
  grep 'tone:' /tmp/tone5c.log | sed 's/.*tone: /clockpale 5c tone: /; s/pageLight.*art=/art=/' | uniq | tail -40 ;;
unfoldupdate) # bug-075: an update open in Closed stays the update through Open portrait, Book, Tabletop and back (J-1, pose parity)
  launch -qaRoute release/dawnwalker/dawnwalker@1.1; snap unfoldupdate 1-closed
  fold 180 portrait; sleep 3; snap unfoldupdate 2-open-portrait
  fold 90 landscape-left; sleep 3; snap unfoldupdate 3-book
  fold 120 portrait; sleep 3; snap unfoldupdate 4-tabletop
  fold 0 portrait; sleep 3; snap unfoldupdate 5-closed-again ;;
unfoldupdate2) # bug-075 other doors: scrolled mid-update, and an update opened from the Updates tab
  launch -qaRoute release/dawnwalker/dawnwalker@1.1; sim-use swipe --from 233,560 --to 233,160 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap unfoldupdate2 1a-closed-scrolled
  fold 180 portrait; sleep 3; snap unfoldupdate2 1b-open-portrait
  fold 90 landscape-left; sleep 3; snap unfoldupdate2 1c-book
  launch -qaRoute two-update/updates; sleep 2; snap unfoldupdate2 2a-updates-tab
  row=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E "Button .*(Out on PS5|New)" | head -1 | python3 -c 'import re,sys;m=re.search(r"\(([0-9.]+),([0-9.]+) ([0-9.]+)x([0-9.]+)\)",sys.stdin.read());print("%d,%d"%(float(m[1])+float(m[3])/2,float(m[2])+float(m[4])/2)) if m else None' 2>/dev/null); echo "row tap: $row"
  [ -n "$row" ] && [ "$row" != None ] && sim-use tap -x ${row%,*} -y ${row#*,} --device "$UDID" >/dev/null 2>&1; sleep 3; snap unfoldupdate2 2b-updates-opened
  fold 180 portrait; sleep 3; snap unfoldupdate2 2c-open-portrait
  fold 90 landscape-left; sleep 3; snap unfoldupdate2 2d-book
  fold 180 portrait; sleep 3; snap unfoldupdate2 2e-open-portrait-again
  fold 0 portrait; sleep 3; snap unfoldupdate2 2f-closed-again ;;
rails) # R-7: the four sideways rails, at rest (trailing fade only) and scrolled (leading fade too)
  launch -qaRoute gamepage/dawnwalker; scroll_end 233,560 233,160 similar; rail 1-youmightalsolike '#similarGame'
  launch -qaRoute fill-library/12 -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; rail 2-library-chips 'Button +"All '
  launch -qaRoute first-run; sim-use tap --label "Skip for now" --device "$UDID" >/dev/null 2>&1; sleep 3; rail 3-firstrun-popular '#popularAdd'   # the empty Library's Popular on PS5 row (sized to the tiles that fit, so it should fade nowhere)
  launch -qaRoute fill-library/12; fold 120 portrait; sleep 3; rail 4-tabletop-chips 'Button +"All '
  sim-use tap --label "Search" --device "$UDID" >/dev/null 2>&1; sleep 3; rail 5-tabletop-letters '#letter-A' ;;
playstatus) # s-09-play-status: the Add sheet's "Playing it now?" row and reason row, and the game page's status line and "Still playing?" card, std and AX5
  L=UICTContentSizeCategoryL
  for ax in std:$L AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
    launch -qaRoute add/type -UIPreferredContentSizeCategoryName $c; sleep 3; snap playstatus 1-add-closed-$n
    launch -qaRoute add/break -UIPreferredContentSizeCategoryName $c; sleep 3; snap playstatus 2-add-break-closed-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "playing it now|what stopped|taking a break|a bug or crash" | head -8 | sed "s/^/playstatus add-break-$n words: /"
    launch -qaRoute playstatus/dawnwalker/reason -UIPreferredContentSizeCategoryName $c; sleep 4; snap playstatus 3-page-break-closed-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "taking a break|playing now|owned" | head -4 | sed "s/^/playstatus page-$n words: /"
    launch -qaRoute playstatus/dawnwalker/still -UIPreferredContentSizeCategoryName $c; sleep 4; snap playstatus 4-still-closed-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "still playing|unopened|taking a break" | head -4 | sed "s/^/playstatus still-$n words: /"
  done
;;
playstatustt) # s-09-play-status in Tabletop (its own run: a fold can fail, and the Closed shoot should not wait on it): the Add panel and the Still playing card, std and AX5
  for ax in std:UICTContentSizeCategoryL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
    launch -qaRoute add/type -UIPreferredContentSizeCategoryName $c; fold 120 portrait; sleep 5; snap playstatustt 1-add-tabletop-$n
    if [ "$n" = AX5 ]; then # the panel opens with the results leading; swipe down to the top and read the "Playing it now?" row (Iris)
      sim-use swipe --from 335,640 --to 335,900 --duration 0.4 --device "$UDID" >/dev/null 2>&1; sleep 2; snap playstatustt 1b-add-tabletop-AX5-top
      sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "playing it now|playing now|taking a break|finished" | head -5 | sed "s/^/playstatustt add-AX5-top words: /"
    fi
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "playing it now|taking a break|pose:" | head -4 | sed "s/^/playstatustt add-$n words: /"
    launch -qaRoute playstatus/dawnwalker/still -UIPreferredContentSizeCategoryName $c; fold 120 portrait; sleep 5; snap playstatustt 2-still-tabletop-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "still playing|pose:" | head -4 | sed "s/^/playstatustt still-$n words: /"
  done ;;
stopwhen) # s-09-break-since-when (Iris): the Add sheet with Taking a break + a reason + "About 3 months ago" (the tallest case), and Finished + "A year or more", Closed std and AX5; scrolled so the "When did you stop?" row shows whole
  torow() { local i y; for i in $(seq 1 12); do y=$(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 'A year or more' | grep -o '([0-9-]*,[0-9-]*' | cut -d, -f2); [ -n "$y" ] && [ "$y" -le 600 ] && break; sim-use swipe --from 233,560 --to 233,380 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 0.8; done; echo "stopwhen torow: chip y=${y:-none} after $i"; sleep 2; }
  for ax in std:UICTContentSizeCategoryL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
    launch -qaRoute add/break/stop -UIPreferredContentSizeCategoryName $c; sleep 3; snap stopwhen 1-break-closed-$n
    torow; snap stopwhen 2-break-row-closed-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "what stopped|a bug or crash|when did you|months ago|month ago|a year or more" | head -10 | sed "s/^/stopwhen break-$n words: /"
    launch -qaRoute add/finished -UIPreferredContentSizeCategoryName $c; sleep 3; torow; snap stopwhen 3-finished-row-closed-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "finished|when did you|months ago|month ago|a year or more" | head -8 | sed "s/^/stopwhen finished-$n words: /"
  done ;;
honestsearch) # bug-165: the Add sheet's search row for a game we can't get updates for (CoD MW4), Closed std and AX5, keyboard left up; then (Iris on #1038) the Library with only MW4 and no alerts offer, and the bell popover, std and AX5
  for ax in std:UICTContentSizeCategoryL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
    honestsearch_one $c $n
    launch -qaRoute add-via-search/403310/library -UIPreferredContentSizeCategoryName $c; sleep 14
    sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap honestsrc 4-tile-scrolled-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "can’t get|alertsOffer|know when" | head -4 | sed "s/^/honestsearch tile-$n words: /"
    t=$(sim-use ui --device "$UDID" 2>/dev/null | grep -o '#tile-[A-Za-z0-9._-]*' | head -1)
    [ -n "$t" ] && sim-use tap "$t" --wait-timeout 5 --device "$UDID" >/dev/null 2>&1; sleep 4
    sim-use tap "#rail.notify" --wait-timeout 6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap honestsrc 5-bell-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "no alerts|menuNote|rail.notify|tile-" | head -4 | sed "s/^/honestsearch bell-$n words: /"
  done ;;
pressrows) # bug-178 (Jun, Leah; Nadia): press-only PS5 updates show on the game page as "Reported on PS5", with the honest no-notes line and link row: Astro Bot (igdb 303811) and Gran Turismo 7 (101006), Closed std and AX5, the page and one scroll; Book std for Astro Bot
  # The system alerts prompt can come up after the tile tap (39c4c68: both Astro std stills were SpringBoard), and at AX5 the tile sits
  # below the deck (39c4c68: both AX5 page stills stayed on the Library). So: answer any prompt, scroll to the tile if it isn't on screen,
  # tap it, then answer a prompt again.
  pr_noprompt() { sim-use tap --label "Not now" --wait-timeout 3 --device "$UDID" >/dev/null 2>&1; sleep 1
    sim-use tap --label "Don’t Allow" --wait-timeout 2 --device "$UDID" >/dev/null 2>&1; }
  pr_open() { pr_noprompt
    t=$(sim-use ui --device "$UDID" 2>/dev/null | grep -o '#tile-[A-Za-z0-9._-]*' | head -1)
    for _ in 1 2 3; do [ -n "$t" ] && break
      sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2
      t=$(sim-use ui --device "$UDID" 2>/dev/null | grep -o '#tile-[A-Za-z0-9._-]*' | head -1); done
    echo "pressrows tile: ${t:-none}"
    [ -n "$t" ] && sim-use tap "$t" --wait-timeout 5 --device "$UDID" >/dev/null 2>&1; sleep 4
    sim-use tap --label "Don’t Allow" --wait-timeout 2 --device "$UDID" >/dev/null 2>&1; sleep 1
    # 1eb6ca5: on the run's first launch the prompt swallowed the tile tap (Astro std stayed on the Library). Tap again if the tile is still there.
    if [ -n "$t" ] && sim-use ui --device "$UDID" 2>/dev/null | grep -q -- "$t"; then
      echo "pressrows tile: tapping again"; sim-use tap "$t" --wait-timeout 5 --device "$UDID" >/dev/null 2>&1; sleep 4; fi; }
  for g in 303811:astro 101006:gt7; do id=${g%%:*}; nm=${g#*:}
    for ax in std:UICTContentSizeCategoryL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
      launch -qaRoute add-via-search/$id/library -UIPreferredContentSizeCategoryName $c; sleep 12
      pr_open; snap pressrows 1-$nm-page-$n
      sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "reported|found yet|aren’t available|official|news page|update" | head -8 | sed "s/^/pressrows $nm-$n words: /"
      sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap pressrows 2-$nm-scrolled-$n
      sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "reported|all updates|no notes" | head -8 | sed "s/^/pressrows $nm-scrolled-$n words: /"
    done
  done
  launch -qaRoute add-via-search/303811/library -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 12
  pr_open; fold 90 landscape-left; sleep 5; snap pressrows 3-astro-book-std
  sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "reported|found yet|pose:" | head -8 | sed "s/^/pressrows book words: /"
  ;;
headercrop) # bug-189 (Iris): the game page's art band crops key art 30% down, not the centre, so heads stay whole: GTA VI (igdb 52189), Galactic Racer (381248), Belmont's Curse (389434) and Dawnwalker; Closed portrait and landscape, Open and Book, std and AX5; before (-qaHeaderCentre YES, the old centre crop) and after
  for g in index-game/52189:gta6 index-game/381248:racer index-game/389434:belmont gamepage/dawnwalker:dawn; do r=${g%%:*}; nm=${g#*:}
    for ax in std:UICTContentSizeCategoryL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
      for v in before after; do x=""; [ $v = before ] && x="-qaHeaderCentre YES"
        launch -qaRoute $r -UIPreferredContentSizeCategoryName $c $x; sleep 12; snap headercrop $nm-$n-1-closed-$v
        fold 180 landscape-left; sleep 4; snap headercrop $nm-$n-3-open-$v
        fold 90 landscape-left; sleep 4; snap headercrop $nm-$n-4-book-$v
        launch -qaRoute $r -UIPreferredContentSizeCategoryName $c -qaOrientation landscape $x; sleep 12; snap headercrop $nm-$n-2-closedland-$v
      done
    done
  done ;;
headercrop2) # bug-189 (Iris on #1057): short bands anchor at 15%: GTA VI and Belmont in Closed landscape std, Belmont AX5 in Closed portrait and landscape
  for g in index-game/52189:gta6:std index-game/389434:belmont:std index-game/389434:belmont:AX5; do IFS=: read -r r nm n <<<"$g"
    [ $n = AX5 ] && c=$AX5 || c=UICTContentSizeCategoryL
    if [ $n = AX5 ]; then launch -qaRoute $r -UIPreferredContentSizeCategoryName $c; sleep 12; snap headercrop2 $nm-$n-1-closed; fi
    launch -qaRoute $r -UIPreferredContentSizeCategoryName $c -qaOrientation landscape; sleep 12; snap headercrop2 $nm-$n-2-closedland
  done ;;
newsload) # bug-192 (product owner, beta 6: "Couldn't load news" on every game with a good connection): each game's News section on the live feed, Closed std, with the app's news log line that names what the load did
  for g in dawnwalker bg3 astro-bot kcd2 wukong yotei gta-vi elden-ring alan-wake-2 cyberpunk-2077; do
    launch -qaRoute gamepage/$g/news; sleep 15; snap newsload $g
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "load news|no news|loading news" | head -2 | sed "s/^/newsload $g words: /"
  done
  xcrun simctl spawn "$UDID" log show --last 10m --info --style compact --predicate 'subsystem == "co.codeconnectors.playscribe" AND category == "news"' 2>/dev/null | grep 'news:' | sed "s/^/newsload log: /" | tail -30
  ;;
beta7) # bug-195/196/197 (beta 6): GTA VI News (no headlines: honest line, tab kept) and Gallery (feed trailers); BG3 header from the feed's wide art;
  # eFootball 2024's cover-only header (flat band, sharp cover, title beside) light and dark in Closed, and in Book and Open.
  launch -qaRoute gamepage/gta-vi/news; sleep 12; snap beta7 1-gtavi-news
  launch -qaRoute gamepage/gta-vi/gallery; sleep 12; snap beta7 2-gtavi-gallery
  launch -qaRoute gamepage/bg3; sleep 12; snap beta7 3-bg3-header
  for ap in light dark; do launch -qaRoute gamepage/efootball-2024 -qaAppearance $ap; sleep 12; snap beta7 4-efootball2024-closed-$ap; done
  launch -qaRoute gamepage/efootball-2024; sleep 10; fold 90 landscape-left; sleep 6; snap beta7 5-efootball2024-book
  fold 180 landscape-left; sleep 6; snap beta7 6-efootball2024-open
  ;;
reel) # s-11b (Iris, 24 Dec): the world reel on the Tabletop comeback stage: std and AX5, light and dark, one frame mid-crossfade
  # (-qaMotionTime 6.6: still 1 at 50% over still 0), one still under Reduce Motion; Closed and Book unchanged (no reel outside Tabletop).
  # First a Closed launch with the app's process checked, so a fold failure says whether the app was running (two fold failures at 9dc577b).
  launch -qaRoute comeback/dawnwalker/bug; sleep 5; snap reel 0-closed-first
  xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | grep -i playscribe | sed "s/^/reel app: /" | head -2 || true
  sim-use ui --device "$UDID" 2>/dev/null | head -5 | sed "s/^/reel ui: /"
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    for ap in light dark; do
      launch -qaRoute comeback/dawnwalker/bug -qaAppearance $ap -qaMotionTime 2; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 6
      snap reel 1-tabletop-$tag-$ap-hold
    done
  done
  xcrun simctl ui "$UDID" content_size large
  launch -qaRoute comeback/dawnwalker/bug -qaMotionTime 6.6; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 6; snap reel 2-tabletop-std-midfade
  launch -qaRoute comeback/dawnwalker/bug -qaReduceMotion YES; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 8; snap reel 3-tabletop-std-reducemotion
  launch -qaRoute comeback/dawnwalker/bug; sleep 4; snap reel 4-closed-std
  launch -qaRoute comeback/dawnwalker/bug; fold 90 landscape-left; sleep 4; snap reel 5-book-std
  fold 0 portrait ;;
newstabletop) # bug-220 (Iris 25 Dec): Tabletop News in the lower panel, the stage keeps the newest story (hidden from VoiceOver). Quiet
  # game with the series block and a busy game, std and AX5, light: at rest, scrolled to the last story, and (std) Show all expanded.
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    for kind in series busy; do
      launch -qaRoute news-quiet/dawnwalker/$kind; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 6; snap newstabletop 1-$kind-$tag
      scroll_end 335,880 335,560 newstabletop-$kind-$tag; snap newstabletop 2-$kind-$tag-end
    done
  done
  xcrun simctl ui "$UDID" content_size large
  launch -qaRoute news-quiet/dawnwalker/series; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 6
  # Scroll until Show all's frame is on screen in the lower half (its y between 520 and 900), not just in the tree.
  for i in 1 2 3 4 5 6; do
    y=$(sim-use ui --device "$UDID" 2>/dev/null | grep 'newsSeriesShowAll' | head -1 | grep -o '([0-9.-]*,[0-9.-]*' | cut -d, -f2); y=${y%.*}
    [ -n "$y" ] && [ "$y" -gt 520 ] && [ "$y" -lt 900 ] && break
    sim-use swipe --from 335,880 --to 335,640 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1; done
  echo "newstabletop showall before tap: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'newsSeriesShowAll' | head -1)"
  sim-use tap "#newsSeriesShowAll" --wait-timeout 6 --device "$UDID" >/dev/null 2>&1; sleep 2
  echo "newstabletop showall after tap: $(sim-use ui --device "$UDID" 2>/dev/null | grep -cE 'Sample series story') series rows"
  snap newstabletop 3-series-std-showall
  fold 0 portrait
  ;;
newslead) # s-news-rich-01/02 (Iris's design 24 Dec): a game's News as usual (route /busy: 20 stories, the newest a day old) leads with the
  # lead card, every other row with its game's picture; the News tab on the live feed. Fold poses first, the cover display last.
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    launch -qaRoute news-quiet/dawnwalker/busy; fold 90 landscape-left; sleep 5; snap newslead 3-book-$tag
    fold 180 landscape-left; sleep 5; snap newslead 4-open-$tag
    fold 180 portrait; sleep 5; snap newslead 5-openportrait-$tag
    launch -qaRoute news-quiet/dawnwalker/busy; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 6; snap newslead 6-tabletop-$tag
    scroll_end 335,880 335,560 newslead-$tag; snap newslead 6-tabletop-$tag-end
  done
  xcrun simctl ui "$UDID" content_size large
  launch -qaRoute news; fold 90 landscape-left; sleep 10; snap newslead 7-tab-book-std
  fold 0 portrait
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    launch -qaRoute news-quiet/dawnwalker/busy; sleep 6; snap newslead 1-closed-$tag
  done
  xcrun simctl ui "$UDID" content_size large
  launch -qaRoute news-quiet/dawnwalker/busy -qaAppearance dark; sleep 6; snap newslead 2-closed-std-dark
  launch -qaRoute news; sleep 10; snap newslead 8-tab-closed-std
  launch -qaRoute news -qaAppearance dark; sleep 10; snap newslead 9-tab-closed-std-dark
  ;;
newsleadreel) # s-news-rich-02 lead reel (Iris 25 Dec): only the lead's picture moves (#1084's reel over up to 3 pool pictures). Closed std:
  # mid-crossfade (-qaMotionTime 6.6), at rest (t 2), and under Reduce Motion (the lead's own picture, still); dark mid-crossfade.
  launch -qaRoute news-quiet/dawnwalker/busy -qaMotionTime 2; sleep 6; snap newsleadreel 1-closed-std-hold
  launch -qaRoute news-quiet/dawnwalker/busy -qaMotionTime 6.6; sleep 6; snap newsleadreel 2-closed-std-midfade
  launch -qaRoute news-quiet/dawnwalker/busy -qaMotionTime 6.6 -qaAppearance dark; sleep 6; snap newsleadreel 3-closed-std-dark-midfade
  launch -qaRoute news-quiet/dawnwalker/busy -qaReduceMotion YES; sleep 6; snap newsleadreel 4-closed-std-reducemotion
  ;;
newsleadhold) # Iris 25 Dec follow-up to s-news-rich-02: the lead keeps the picture it opened with until the next visit. One launch,
  # feed stills held back 12 s (-qaStillsAfter): before (4 s) and after (20 s) must show the same lead picture. Run 51852024234 traced
  # (a diagnostic build) the offered pool switching to a feed still at about 11 s while the held picture stayed.
  launch -qaRoute news-quiet/dawnwalker/busy -qaStillsAfter 12; sleep 4; snap newsleadhold 1-closed-std-before
  sleep 16; snap newsleadhold 2-closed-std-after
  ;;
newsquiet) # s-news-quiet-01/04/05 (Iris's design 24 Dec): a quiet game's News (the dated line, "Older stories", 10 rows) and a never-covered
  # game ("No stories about <Game> found yet."), no network, in all six poses at std and AX5 (quiet), light, plus dark std.
  # Fold poses first, the cover display last (header rule: a landscape launch on the cover leaves later folds stuck).
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    launch -qaRoute news-quiet/dawnwalker; fold 90 landscape-left; sleep 5; snap newsquiet 3-book-$tag
    fold 180 landscape-left; sleep 5; snap newsquiet 4-open-$tag
    fold 180 portrait; sleep 5; snap newsquiet 5-openportrait-$tag
    launch -qaRoute news-quiet/dawnwalker; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 6; snap newsquiet 6-tabletop-$tag
  done
  fold 0 portrait
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    launch -qaRoute news-quiet/dawnwalker; sleep 5; snap newsquiet 1-closed-$tag
  done
  xcrun simctl ui "$UDID" content_size large
  launch -qaRoute news-quiet/dawnwalker -qaAppearance dark; sleep 5; snap newsquiet 7-closed-std-dark
  launch -qaRoute news-quiet/dawnwalker/none; sleep 5; snap newsquiet 8-closed-std-none
  launch -qaRoute news-quiet/dawnwalker/none -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL; sleep 5; snap newsquiet 9-closed-ax5-none
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    launch -qaRoute news-quiet/dawnwalker -qaOrientation landscape; sleep 5; snap newsquiet 2-closedland-$tag
  done
  xcrun simctl ui "$UDID" content_size large
  ;;
newsseries) # s-news-quiet-03 (Iris's design 24 Dec): "From the <Series> series" under the quiet line, 5 rows naming their game, "Show all 7",
  # then "Older stories"; all six poses at std and AX5, dark std, Show all pressed, and the series under "No stories about <Game> found yet.".
  # Fold poses first, the cover display last (header rule: a landscape launch on the cover leaves later folds stuck).
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    launch -qaRoute news-quiet/dawnwalker/series; fold 90 landscape-left; sleep 5; snap newsseries 3-book-$tag
    fold 180 landscape-left; sleep 5; snap newsseries 4-open-$tag
    fold 180 portrait; sleep 5; snap newsseries 5-openportrait-$tag
    launch -qaRoute news-quiet/dawnwalker/series; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 6; snap newsseries 6-tabletop-$tag
  done
  fold 0 portrait
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    launch -qaRoute news-quiet/dawnwalker/series; sleep 5; snap newsseries 1-closed-$tag
  done
  xcrun simctl ui "$UDID" content_size large
  launch -qaRoute news-quiet/dawnwalker/series -qaAppearance dark; sleep 5; snap newsseries 7-closed-std-dark
  launch -qaRoute news-quiet/dawnwalker/series; sleep 5
  sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "newsSeries|From the|Show all" | head -6 | sed "s/^/newsseries words: /"
  # Show all sits below the fold in Closed std: scroll it on screen first, log where it is, then tap it (run 51629944352 tapped it off screen and opened a story).
  sim-use swipe --from 233,600 --to 233,250 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2
  echo "newsseries showall before tap: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'newsSeriesShowAll' | head -1)"
  sim-use tap "#newsSeriesShowAll" --wait-timeout 6 --device "$UDID" >/dev/null 2>&1; sleep 2
  echo "newsseries showall after tap: $(sim-use ui --device "$UDID" 2>/dev/null | grep -cE 'Sample series story') series rows"
  snap newsseries 8-closed-std-showall
  launch -qaRoute news-quiet/dawnwalker/none/series; sleep 5; snap newsseries 9-closed-std-none
  # The quiet PR's own cases in the same run (one dispatch for both PRs; a second lane after this one would fold after a landscape launch).
  launch -qaRoute news-quiet/dawnwalker; sleep 5; snap newsseries 10-closed-std-quietonly
  launch -qaRoute news-quiet/dawnwalker/none; sleep 5; snap newsseries 11-closed-std-neveronly
  launch -qaRoute news-quiet/dawnwalker/none -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL; sleep 5; snap newsseries 12-closed-ax5-neveronly
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    launch -qaRoute news-quiet/dawnwalker/series -qaOrientation landscape; sleep 5; snap newsseries 2-closedland-$tag
  done
  xcrun simctl ui "$UDID" content_size large
  ;;
honestfix) # bug-165 (Iris on #1038): CoD MW4's hero chip says "Can’t get PS5 updates" like its tile; the tile caption shown scrolled; the bell's line as primary text in a popover; plus the search row; Closed std and AX5
  for ax in std:UICTContentSizeCategoryL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
    honestsearch_one $c $n
    launch -qaRoute add-via-search/403310/library -UIPreferredContentSizeCategoryName $c; sleep 12; snap honestsrc 4-hero-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "can’t get|released" | head -4 | sed "s/^/honestfix hero-$n words: /"
    sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap honestsrc 4-tile-scrolled-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "can’t get|tile-" | head -4 | sed "s/^/honestfix tile-$n words: /"
    launch -qaRoute add-via-search/403310/library -UIPreferredContentSizeCategoryName $c; sleep 12
    t=$(sim-use ui --device "$UDID" 2>/dev/null | grep -o '#tile-[A-Za-z0-9._-]*' | head -1)
    [ -n "$t" ] && sim-use tap "$t" --wait-timeout 5 --device "$UDID" >/dev/null 2>&1; sleep 4
    sim-use tap "#rail.notify" --wait-timeout 6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap honestsrc 5-bell-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "no alerts|menuNote|railMenu" | head -4 | sed "s/^/honestfix bell-$n words: /"
  done ;;
honestsrc) # bug-169 + bug-165 (Jun, Takashi): the honest lines of a game whose notes we cannot read (QA flag on Dawnwalker; Fortnite on the live feed) (game page run line, update page), and a game we can't get updates for (Call of Duty MW4, igdb 403310): the search row, the tile and the bell menu; Closed std and AX5
  for ax in std:UICTContentSizeCategoryL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
    launch -qaRoute no-notes-run/dawnwalker/6/unreadable -UIPreferredContentSizeCategoryName $c; sleep 4; snap honestsrc 1-unreadable-page-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "can’t show|found yet|noNotesRunLine" | head -3 | sed "s/^/honestsrc page-$n words: /"
    launch -qaRoute no-notes-run/dawnwalker/1/unreadable/open/link -UIPreferredContentSizeCategoryName $c; sleep 4; snap honestsrc 2-unreadable-update-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "aren’t available|new version is out|found yet|noPatchNotes|notesLinkRow|official news" | head -4 | sed "s/^/honestsrc update-$n words: /"
    honestsearch_one $c $n
    launch -qaRoute add-via-search/403310/library -UIPreferredContentSizeCategoryName $c; sleep 12; snap honestsrc 4-tile-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "can’t get|tile-" | head -4 | sed "s/^/honestsrc tile-$n words: /"
    if [ "$n" = std ]; then
      t=$(sim-use ui --device "$UDID" 2>/dev/null | grep -o '#tile-[A-Za-z0-9._-]*' | head -1)
      [ -n "$t" ] && sim-use tap "$t" --wait-timeout 5 --device "$UDID" >/dev/null 2>&1; sleep 4
      sim-use tap "#rail.notify" --wait-timeout 6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap honestsrc 5-bell-$n
      sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "no alerts|notify me|menuNote|railMenu" | head -4 | sed "s/^/honestsrc bell-$n words: /"
    fi
  done ;;
reasonmenu) # bug-164 (Jun, Takashi; Iris): the game page's status line names the break reason, and the rail Status menu on a break shows every row (taller popover, scroll indicator flash): Closed std + AX5, Book std, Tabletop std + AX5
  menuopen() { sim-use tap "#rail.status" --wait-timeout 6 --device "$UDID" >/dev/null 2>&1; sleep 2; }
  for ax in std:UICTContentSizeCategoryL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
    for r in reason content drifted; do
      launch -qaRoute playstatus/dawnwalker/$r -UIPreferredContentSizeCategoryName $c; sleep 4; snap reasonmenu 1-line-$r-closed-$n
      sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "taking a break|rail.status" | head -3 | sed "s/^/reasonmenu line-$r-$n words: /"
      [ "$n" = AX5 ] && break
    done
    menuopen; snap reasonmenu 2-menu-closed-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -E "railMenuRow|railMenuList" | head -20 | sed "s/^/reasonmenu menu-closed-$n: /"
  done
  launch -qaRoute playstatus/dawnwalker/content -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; fold 90 landscape-left; sleep 5; menuopen; snap reasonmenu 3-menu-book-std
  sim-use ui --device "$UDID" 2>/dev/null | grep -E "railMenuRow|railMenuList|pose:" | head -20 | sed "s/^/reasonmenu menu-book-std: /"
  for ax in std:UICTContentSizeCategoryL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
    launch -qaRoute playstatus/dawnwalker/content -UIPreferredContentSizeCategoryName $c; fold 120 portrait; sleep 5; menuopen; snap reasonmenu 4-menu-tabletop-$n
    sim-use ui --device "$UDID" 2>/dev/null | grep -E "railMenuRow|railMenuList|pose:" | head -20 | sed "s/^/reasonmenu menu-tabletop-$n: /"
  done ;;
stalelikely) # bug-167 (Jun, Takashi; Nadia, Ezra): a likely update 40 days old reads "Out on PC <date>" (assumed) or "Announced <date>" (pending), never "Likely on PS5" and never a bare date: update page Closed std + AX5, Book std (game page row beside it), Tabletop std
  for st in live-assumed live-pending; do
    launch -qaRoute ps5-state/dawnwalker/$st/old -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 4; snap stalelikely 1-$st-closed-std
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "out on pc|announced|likely on ps5" | head -4 | sed "s/^/stalelikely $st closed-std words: /"
  done
  launch -qaRoute ps5-state/dawnwalker/live-assumed/old -UIPreferredContentSizeCategoryName $AX5; sleep 4; snap stalelikely 2-live-assumed-closed-AX5
  # Iris on #1039: the update page's line drops the date on the PS5 day, and keeps the PC date when the days differ (olddiff); std and AX5.
  for ax in std:UICTContentSizeCategoryL AX5:$AX5; do
    launch -qaRoute ps5-state/dawnwalker/live-assumed/olddiff -UIPreferredContentSizeCategoryName ${ax#*:}; sleep 4; snap stalelikely 5-olddiff-closed-${ax%%:*}
    sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "out on pc|likely on ps5" | head -4 | sed "s/^/stalelikely olddiff-${ax%%:*} words: /"
  done
  sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "out on pc|likely on ps5" | head -4 | sed "s/^/stalelikely closed-AX5 words: /"
  launch -qaRoute ps5-state/dawnwalker/live-assumed/old -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; fold 90 landscape-left; sleep 5; snap stalelikely 3-live-assumed-book-std
  sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "out on pc|likely on ps5|pose:" | head -6 | sed "s/^/stalelikely book-std words: /"
  launch -qaRoute ps5-state/dawnwalker/live-assumed/old -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; fold 120 portrait; sleep 5; snap stalelikely 4-live-assumed-tabletop-std
  sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "out on pc|likely on ps5|pose:" | head -6 | sed "s/^/stalelikely tabletop-std words: /" ;;
releaseday) # bug-149: a game out TODAY in the Upcoming tab says "Out today" on the stage (eyebrow and line) and the tile, in every place
  launch -qaRoute library/upcoming-today -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 3; snap releaseday 1-closed-std
  sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "out today|not out yet" | head -6 | sed 's/^/releaseday closed-std words: /'
  launch -qaRoute library/upcoming-today -UIPreferredContentSizeCategoryName $AX5; sleep 3; snap releaseday 2-closed-AX5
  launch -qaRoute library/upcoming-today -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; fold 120 portrait; sleep 4; snap releaseday 3-tabletop-std
  sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "out today|not out yet|pose:" | head -6 | sed 's/^/releaseday tabletop-std words: /'
  launch -qaRoute library/upcoming-today -UIPreferredContentSizeCategoryName $AX5; fold 120 portrait; sleep 4; snap releaseday 4-tabletop-AX5
  sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "out today|not out yet|pose:" | head -6 | sed 's/^/releaseday tabletop-AX5 words: /' ;;
switchtt) # bug-playing-upcoming-switch-ax5-small: real Tabletop at AX5. Tries portrait-first then fold, and fold-then-portrait, at hinge angles 90 120 60 130 until the app reports "pose: tabletop"
  for t in playing upcoming; do
    launch -qaRoute library/$t -UIPreferredContentSizeCategoryName $AX5; got=no
    for ord in rotate-first fold-first; do for ang in 90 120 60 130; do
      if [ $ord = rotate-first ]; then sim-use ios rotate portrait --device "$UDID" >/dev/null 2>&1; sleep 3; sim-use ios fold $ang --device "$UDID" >/dev/null 2>&1; sleep 5
      else sim-use ios fold $ang --device "$UDID" >/dev/null 2>&1; sleep 4; sim-use ios rotate portrait --device "$UDID" >/dev/null 2>&1; sleep 4; fi
      pl=$(sim-use ui --device "$UDID" 2>/dev/null | grep -o "pose: [a-z]*" | head -1); echo "switchtt $t $ord $ang: $pl"
      [ "$pl" = "pose: tabletop" ] && { got=yes; break 2; }
    done; done
    echo "switchtt $t: tabletop reached: $got"
    snap switchtt 4-tabletop-AX5-$t
    sim-use swipe --from 335,880 --to 335,620 --device "$UDID" >/dev/null 2>&1; sleep 2; snap switchtt 4b-tabletop-AX5-$t-scrolled
  done ;;
plusend) # bug-psplus-card-missing-cover-empty-grid + r060-psplus-compact-ax3: the end of the Library (PS Plus card) in every pose, std and AX5.
  # Each step logs the element type of every PS Plus title in the outline: each must be a Button (never a bare text element).
  # Rotation is set again after each fold (a fold can reset it), and the page is swiped until the last PS Plus title is in the
  # outline, then twice more to the end (an unchanged outline after one swipe is not the end: run 45541589244 stopped early).
  # Swipes start clear of the tiles, rail and the bottom edge (run 45546236061: Tabletop from y 900 and Open landscape AX5 from
  # the middle of the page never scrolled).
  pose() { sim-use ios fold "$1" --device "$UDID" >/dev/null 2>&1; sleep 4; sim-use ios rotate "$2" --device "$UDID" >/dev/null 2>&1; sleep 4; }
  to_plus() { # fromX,fromY toX,toY label
    local i k
    for i in $(seq 1 25); do
      # Stop on the card's heading, not a month's titles: a title list went stale when the lineup changed (3909126: every pose
      # hit 25 swipes and the run timed out twice, though the card was there).
      sim-use ui --device "$UDID" 2>/dev/null | grep -q 'PS Plus, this month' && { for k in 1 2; do sim-use swipe --from "$1" --to "$2" --duration 0.3 --device "$UDID" >/dev/null 2>&1; sleep 1; done; break; }
      sim-use swipe --from "$1" --to "$2" --duration 0.3 --device "$UDID" >/dev/null 2>&1; sleep 1
    done; echo "to plus ($3): $i swipes; $(sim-use ui --device "$UDID" 2>/dev/null | head -1)"; }
  plus() { snap plusend "$1"; echo "plus titles $1: $(f="$OUT/$SHA-plusend-$1-$( [ "$(did)" = 3 ] && echo inner || echo outer)-ui.txt"; awk '/PS Plus, this month/{p=1;next} p&&/^ *@[0-9]+ +(Button|StaticText) /&&!/#/' "$f" | grep -vE '"(Add game|View|Not now|Turn on alerts)"|"[0-9]+:[0-9]+ [AP]M"' | head -6 | sed -E 's/^ *@[0-9]+ +//' | cut -c1-70 | tr '\n' ';')"; }
  for ax in std:UICTContentSizeCategoryL AX5:$AX5; do n=${ax%%:*}; c=${ax#*:}
    launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $c; pose 0 portrait
    to_plus 300,600 300,150 closed-portrait; plus $n-1-closed-portrait
    launch -qaRoute library/playing -qaOrientation landscape -UIPreferredContentSizeCategoryName $c
    to_plus 400,400 400,80 closed-landscape; plus $n-2-closed-landscape
    launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $c
    pose 180 landscape-left; to_plus 200,560 200,140 open-landscape; plus $n-3-open-landscape
    pose 90 landscape-left; to_plus 700,600 700,120 book; plus $n-4-book
    pose 90 portrait; to_plus 450,800 450,520 tabletop; plus $n-5-tabletop
    pose 180 portrait; to_plus 500,850 500,150 open-portrait; plus $n-6-open-portrait
  done ;;
crashrow) # r070: the Send a crash report row under Version (a seeded sample report), Closed portrait and Book, std and AX5,
  # light and dark; then the same screen with no report (row absent). The bottom of Settings is reached by swiping up.
  # Settings at AX5 is several times longer: 8 swipes stopped at the Video section (run 46195233021), so swipe until the
  # row or, with none, the last line shows (at most 40).
  bottom() { local i; for i in $(seq 1 40); do sim-use ui --device "$UDID" 2>/dev/null | grep -qE '#crashReportRow|#settingsLastLine' && [ $i -gt 2 ] && break; sim-use swipe --from "$1" --to "$2" --duration 0.4 --device "$UDID" >/dev/null 2>&1; sleep 0.6; done; sleep 2; }
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size
    for ap in light dark; do
      launch -qaRoute settings -qaCrashReport YES -qaAppearance $ap; bottom 233,560 233,120; snap crashrow "present-closed-$ap-${size%%-*}"
      n=$(grep -c '#crashReportRow' "$(ls "$OUT/$SHA"-crashrow-present-closed-$ap-${size%%-*}-*-ui.txt | head -1)")
      echo "crashrow closed $ap $size: $n row"
      [ "$n" -ge 1 ] || { echo "FAIL crashrow: no row with a report, closed $ap $size"; FAILED="$FAILED crashrow-present-$ap-${size%%-*}"; }
      fold 90 landscape-left; sleep 3; bottom 240,560 240,120; snap crashrow "present-book-$ap-${size%%-*}"; fold 0 portrait
    done
  done
  xcrun simctl ui "$UDID" content_size large
  launch -qaRoute settings -qaCrashReport NO -qaAppearance light; bottom 233,560 233,120; snap crashrow absent-closed-light-large
  n=$(grep -c '#crashReportRow' "$(ls "$OUT/$SHA"-crashrow-absent-*-ui.txt | head -1)")
  [ "$n" = 0 ] || { echo "FAIL crashrow: row shown with no report"; FAILED="$FAILED crashrow-absent"; }
  fold 0 portrait ;;
outercover) # OC-5 (bug-outercover-wordmark-contrast): the open-pose outer cover on a dark cover (Dawnwalker) and a light one
  # (Astro Bot), Still and Animated, light and dark mode. Opened at 130 portrait; display 1 is the outer display (its still is
  # saved as a rotated framebuffer, so it reads sideways). Inner still beside it for which game is open.
  for g in dawnwalker astro-bot; do for ap in light dark; do for m in still animated; do
    xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; sim-use ios fold 0 --device "$UDID" >/dev/null 2>&1; sleep 3
    xcrun simctl launch "$UDID" $B -qaRoute "gamepage/$g" -qaAppearance $ap -outerCoverMode $m >/dev/null; mark; sleep 8
    sim-use ios fold 130 --device "$UDID" >/dev/null 2>&1; sleep 10
    f="$OUT/$SHA-outercover-$g-$ap-$m"
    xcrun simctl io "$UDID" screenshot --display=1 "$f-outer-shot.png" >/dev/null 2>&1
    xcrun simctl io "$UDID" screenshot --display=3 "$f-inner-shot.png" >/dev/null 2>&1
    echo "$f: $(since) outer $(wc -c < "$f-outer-shot.png" 2>/dev/null || echo 0) bytes, inner $(wc -c < "$f-inner-shot.png" 2>/dev/null || echo 0) bytes"
    [ "$(wc -c < "$f-outer-shot.png" 2>/dev/null || echo 0)" -ge 20000 ] || { echo "BLACK FRAME: $f-outer"; FAILED="$FAILED black:outercover-$g-$ap-$m"; }
  done; done; done
  sim-use ios fold 0 --device "$UDID" >/dev/null 2>&1; LASTFOLD="0 portrait" ;;
schemes) # dark and light for the pose set
  for ap in dark light; do
    launch -qaRoute library/playing -qaAppearance $ap -qaOverlay YES
    snap schemes $ap-1-closed; fold 180 landscape-left; snap schemes $ap-2-flat-landscape
    fold 90 landscape-left; snap schemes $ap-3-book; fold 90 portrait; snap schemes $ap-4-tabletop; fold 180 portrait; snap schemes $ap-5-flat-portrait
  done ;;
fullscreen) # bug-071: full-screen video Fit with our controls in the bands; the WebView frame in each -ui.txt is the picture.
  # Our controls hide 3 s after the last touch while playing, so each pose is shot within 1 s of entering, then hidden.
  frames() { echo "frames $1: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'qaFullScreen|qaBands|qaVideoTime|qaVideoState|WebView|Show player controls|mirrorAudit|videoExitFullScreen|videoPlayPause|videoScrubber|videoBack10|videoForward10' | cut -c1-140 | tr '\n' ';')"; }
  tapl() { echo "tap $1: $(sim-use tap --label "$1" --device "$UDID" 2>&1 | head -1)"; sleep "${2:-4}"; }
  enter() { tapl "Full screen" 1; snap fullscreen "$1-entered"; frames "$1"; }
  # -qaHideAfter 20: the controls still auto-hide, but after 20 s, as sim-use took up to 12.5 s between two taps (run 46096007450).
  launch -qaRoute trailer/dQw4w9WgXcQ/dawnwalker -qaOverlay YES -qaVideoTime YES -qaHideAfter 20
  tapl Play 8; snap fullscreen 1-closed-portrait-inline; frames 1
  enter 2-closed-portrait
  sleep 3; frames 2b-still-playing
  sleep 20; snap fullscreen 3-controls-hidden; frames 3
  # bug-073 (Terry, beta 6: in Closed a band tap never brought the controls back; in Open it did): a picture tap after the turn,
  # in the middle of the screen, which is on the picture in either coordinate reading. wakes counts it.
  echo "picture tap: $(sim-use tap -x 339 -y 233 --device "$UDID" 2>&1 | head -1)"; t4=$(sim-use ui --device "$UDID" 2>/dev/null); snap fullscreen 4p-picture-tap
  # bug-073: the picture tap brought the controls back with Exit, in Closed after the turn (read at once: they hide in 3 s); fails the job.
  echo "frames 4p: $(echo "$t4" | grep -E 'qaBands|videoExitFullScreen' | cut -c1-140 | tr '\n' ';')"
  if echo "$t4" | grep -q 'shown=1' && echo "$t4" | grep -q '#videoExitFullScreen'; then echo "ok picture tap shows Exit"
  else echo "FAIL picture tap"; FAILED="$FAILED fullscreen-picture-tap"; fi
  sleep 22
  # Which coordinate space sim-use taps in after the turn is not known, so the band is tapped in both readings.
  echo "band tap: $(sim-use tap -x 339 -y 12 --device "$UDID" 2>&1 | head -1)"; sleep 0.5; frames 4a
  echo "band tap (portrait reading): $(sim-use tap -x 12 -y 339 --device "$UDID" 2>&1 | head -1)"; sleep 0.5; frames 4b
  snap fullscreen 4-band-tap-shows
  # The device stays portrait while the app has turned its scene (as on a phone with rotation lock), and sim-use taps in the
  # device's portrait space. Which way the scene is turned there is not settled (the band tap at 12,339 in run 46050038868 fits
  # both), so Exit is tried at each reading: a landscape point (x, y) is (466 - y, x) or (y, 678 - x). Each try starts hidden:
  # a picture tap, then Exit at once, before the 3 s auto-hide. Exit's centre comes from the measured geometry, as in the UI test.
  g=$(echo "$t4" | grep -o 'pic=[0-9,x]* safe=[0-9,]* full=[0-9x]*' | head -1); pic=${g#pic=}; pic=${pic%% *}; sf=${g#*safe=}; sf=${sf%% *}
  [ -n "$g" ] || { echo "FAIL no geometry in qaFullScreen"; FAILED="$FAILED fullscreen-geometry"; g="pic=0,0,0x0 safe=0,0,0,0 full=0x0"; pic=0,0,0x0; sf=0,0,0,0; }
  fh=${g##*x}; pmax=$(( $(echo "$pic" | cut -d, -f2) + ${pic##*x} )); band=$(( fh - pmax ))
  lx=$(( $(echo "$sf" | cut -d, -f2) + 12 + 22 ))
  if [ "$band" -gt 104 ]; then ly=$(( pmax + 8 + 22 )); else ly=$(( pmax + (band - 44) / 2 + 22 )); fi
  # Also (y, x): every result so far fits it (6cba5b0 missed with both rotations; 12,339 woke the top band, 339,12 hit the picture).
  # bug-073 measurement (runs 46083290466, 46086481097): after the turn sim-use taps land at the same point in window space,
  # but nothing in the top ~70 pt arrives (118,60 lost, 118,80 landed), so Exit now leads the bottom row.
  for xy in "$lx $ly" "$ly $lx" "$((466 - ly)) $lx" "$ly $((678 - lx))"; do
    sleep 22; echo "picture tap: $(sim-use tap -x 233 -y 339 --device "$UDID" 2>&1 | head -1)"
    echo "exit tap at ($xy) from $g: $(sim-use tap -x ${xy% *} -y ${xy#* } --device "$UDID" 2>&1 | head -1)"; sleep 4
    sim-use ui --device "$UDID" 2>/dev/null | grep -q qaFullScreen || { echo "exit reading: $xy"; break; }
  done
  snap fullscreen 5-exited
  # bug-073: hidden, then a picture tap, then Exit leaves full screen and turns back to portrait; fails the job.
  t5=$(ls "$OUT/$SHA"-fullscreen-5-exited-*-ui.txt | head -1)
  if ! grep -q qaFullScreen "$t5" && ! head -1 "$t5" | grep -q landscape; then echo "ok exit returns to portrait"
  else echo "FAIL exit: $(head -1 "$t5"); $(grep -c qaFullScreen "$t5") qaFullScreen"; FAILED="$FAILED fullscreen-exit"; fi
  # The same poses again with the controls held up (-qaBandsStay, internal), so the stills show them (Iris).
  launch -qaRoute trailer/dQw4w9WgXcQ/dawnwalker -qaOverlay YES -qaVideoTime YES -qaBandsStay YES
  tapl Play 8; enter 5b-closed-portrait-turned-shown; tapl "Exit full screen" 3
  fold 0 landscape-left; enter 6-closed-landscape-shown; tapl "Exit full screen" 3
  fold 180 landscape-left; enter 7-flat-landscape-shown
  fold 90 landscape-left; sleep 2; snap fullscreen 8-book-shown; frames 8
  fold 90 portrait; sleep 2; snap fullscreen 9-tabletop-ends-it
  # bug-073: the same at AX5 (Iris); the band glyphs cap at xxxLarge, so the row must look the same.
  fold 0 portrait; sleep 2
  launch -qaRoute trailer/dQw4w9WgXcQ/dawnwalker -qaOverlay YES -qaVideoTime YES -qaBandsStay YES -UIPreferredContentSizeCategoryName $AX5
  tapl Play 8; enter 10-closed-portrait-turned-shown-ax5; tapl "Exit full screen" 3
  fold 0 landscape-left; enter 11-closed-landscape-shown-ax5; tapl "Exit full screen" 3
  fold 180 landscape-left; enter 12-flat-landscape-shown-ax5
  fold 90 landscape-left; sleep 2; snap fullscreen 13-book-shown-ax5; frames 13
  fold 0 portrait; sleep 2
  # Every full-screen tree (those with our qaFullScreen probe) must keep YouTube's buttons from VoiceOver; fails the job.
  "$(dirname "$0")/check-no-youtube-buttons.sh" $(grep -l qaFullScreen "$OUT/$SHA"-fullscreen-*-ui.txt) || FAILED="$FAILED fullscreen-youtube-buttons" ;;
tour) # bug-077: the first-run tour's game row (step 1, empty Library) offers only games whose newest PS5 update has notes,
  # in Popular order: never Roblox (no updates in the feed) or GTA V (newest update has no notes). Closed portrait and Book.
  launch -qaRoute tour/1/empty -qaOverlay YES; sleep 12; snap tour 1-closed-portrait
  fold 90 landscape-left; sleep 4; snap tour 2-book
  # Quinn on #677: with no feed (a first launch offline) fewer than 3 games qualify, so the row is plain Popular, never empty.
  fold 0 portrait; sleep 2
  launch -qaRoute tour/1/empty -qaNoFeed YES -qaOverlay YES; sleep 12; snap tour 3-closed-portrait-no-feed
  t3=$(ls "$OUT/$SHA"-tour-3-*-ui.txt | head -1)
  n3=$(grep -c '#popularAdd' "$t3")
  echo "tour row without the feed: $n3 games: $(grep '#popularAdd' "$t3" | cut -d'"' -f2 | tr '\n' ';')"
  if [ "$n3" -lt 3 ]; then echo "FAIL tour row empty without the feed"; FAILED="$FAILED tour-no-feed"; fi
  for f in $(ls "$OUT/$SHA"-tour-*-ui.txt | grep -v -- -tour-3-); do
    echo "tour row $(basename "$f"): $(grep -E '^ +@[0-9]+ +Button ' "$f" | grep -vE 'Add your first game|Skip|Next|qa' | sed -E 's/^ *@[0-9]+ +Button +//' | cut -c1-40 | tr '\n' ';')"
    if grep -qE '"(Roblox|Grand Theft Auto V)"' "$f"; then echo "FAIL $(basename "$f"): the tour offers a game without notes"; FAILED="$FAILED tour-row"; fi
  done
  fold 0 portrait ;;
notify) # bug-079: every notification type opens its own screen, cold (app not running) and warm (app in the background, left
  # on another screen), no banner. Each payload (ios/tools/qa/*.apns) is pushed with simctl and its banner tapped at the top.
  launch -qaRoute ask-notifications; sleep 3; sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'allow|notif' | head -3
  sim-use tap --label "Allow" --device "$UDID" >/dev/null 2>&1; sleep 2
  # The Settings app's first launch is slow; the first three warm banners in run 46117585194 came while it was still starting.
  xcrun simctl launch "$UDID" com.apple.Preferences >/dev/null; sleep 8
  # The banner shows for a few seconds and the tap sometimes came after it went (run 46120429490: Settings still in front). When
  # Playscribe is not in front 5 s after the tap, the banner was missed, not mis-routed: the same payload is pushed and tapped once more.
  # What the tap opened is still checked below either way.
  # qresp, qclear and banner are defined above the scenarios (shared with personapush).
  # Warm-up, not checked: the run's first banner tap brought nothing up in 3 runs in a row (46165471106: "tapped" twice,
  # still SpringBoard), whatever the kind; every later one landed. One throwaway team alert first, then all 12 are checked.
  launch -qaRoute settings; xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; sleep 5; banner team; echo "notify warm-up: $(qresp)"
  for kind in release plus-leaving release-day issue-fixed date-move team; do
    for mode in cold warm; do
      launch -qaRoute settings
      if [ $mode = cold ]; then xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; else xcrun simctl launch "$UDID" com.apple.Preferences >/dev/null; fi
      sleep 5; banner $kind; snap notify "$kind-$mode"
      t=$(ls "$OUT/$SHA"-notify-$kind-$mode-*-ui.txt | head -1)
      r="qa-response: $(qresp)"
      ps=$(grep -E 'Heading +"PS Plus' "$t" | head -1)
      echo "notify $kind $mode: $r; PS Plus heading: $ps"
      # PS Plus: the card's heading is on screen (it scrolls to the top, or as far as the page goes).
      if [ $kind = plus-leaving ] && [ -z "$ps" ]; then echo "FAIL notify $kind $mode: PS Plus card not on screen"; FAILED="$FAILED notify-$kind-$mode-card"; fi
      case $kind in
        release) want='dawnwalker/dawnwalker@1.1' ;; plus-leaving) want='plus card' ;; team) want='library' ;; *) want='game dawnwalker' ;;
      esac
      echo "$r" | grep -q "$want" || { echo "FAIL notify $kind $mode: wanted $want"; FAILED="$FAILED notify-$kind-$mode"; }
    done
  done
  # Stills Iris asked for: cold start from the PS Plus and update alerts in Closed portrait, Book and Tabletop, at standard and
  # AX5 (system text size, as a notification launch carries no launch arguments). The banner is tapped at the top centre.
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size
    for p in "0 portrait 233 closed" "90 portrait 334 tabletop"; do
      read -r ang ori bx pname <<<"$p"
      for kind in plus-leaving release; do
        xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; fold $ang $ori; sleep 2
        BX=$bx banner $kind; snap notify "$kind-cold-$pname-${size%%-*}"
        t=$(ls "$OUT/$SHA"-notify-$kind-cold-$pname-${size%%-*}-*-ui.txt | head -1)
        echo "notify $kind $pname $size: qa-response: $(qresp)"
        # Book: no banner shows on the inner display, so the alert is opened in Closed and the Duo unfolded (Iris).
        if [ $pname = closed ]; then fold 90 landscape-left; sleep 3; snap notify "$kind-cold-closed-unfolded-book-${size%%-*}"; fi
      done
    done
  done
  xcrun simctl ui "$UDID" content_size large; fold 0 portrait ;;
personapush) # jun-alert-test-push: the persona payloads in ios/tools/qa/persona/ (Apex Legends, worded as the relay words them) for a
  # game added through the real search path, with the live feed. Each alert in the foreground (no banner, the app's own pill) and
  # from a closed app (banner tapped: that update opens). The same pushes Jun makes on Limrun (/mnt/project-files/jun/alert-test-push.md).
  launch -qaRoute ask-notifications; sleep 3; sim-use tap --label "Allow" --device "$UDID" >/dev/null 2>&1; sleep 2
  launch -qaRoute add-via-search/114795/library; sleep 10; snap personapush 0-library
  for p in apex-out apex-notes-added; do
    # The pill shows for 4 s; the first run's still came after it went (47739998088), so the outline is read every 0.5 s for 6 s
    # and the still is taken the moment the pill's words are in it.
    launch; sleep 2; xcrun simctl push "$UDID" $B "$(dirname "$0")/persona/$p.apns" >/dev/null
    seen=""; for n in $(seq 1 12); do l=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'New PS5 update|Notes added' | head -1)
      # Shoot the outer display straight away: snap's pose lookup first took long enough for the pill to go (47751312754).
      [ -n "$l" ] && { xcrun simctl io "$UDID" screenshot --display=1 "$OUT/$SHA-personapush-$p-1-pill-outer-shot.png" >/dev/null 2>&1
        seen="after ${n} reads: $l"; break; }; sleep 0.5; done
    snap personapush "$p-1-foreground-after"; echo "personapush $p foreground pill: ${seen:-not seen in 6 s}"
    # bug-108: no pill for a game added from search is a failure, not a log line (Quinn, #860).
    [ -n "$seen" ] || { echo "FAIL personapush $p: no foreground pill in 6 s"; FAILED="$FAILED personapush-$p-pill"; }
    xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; sleep 4; banner "persona/$p"; snap personapush "$p-2-opened"
    r="qa-response: $(qresp)"; echo "personapush $p: $r"
    echo "$r" | grep -q 'apex-legends/apex-legends@major-2026-11-25' || { echo "FAIL personapush $p: wanted apex-legends/apex-legends@major-2026-11-25"; FAILED="$FAILED personapush-$p"; }
  done ;;
notesbanner) # bug-117: how the alerts read on the closed display, banner untapped, at standard and AX5 (Ezra asked for Valhalla and
  # Dawnwalker, the two long names). The stock payloads plus two Valhalla ones written here with the feed's words (notify.ts
  # alertCopy / notesAddedCopy; nothing is tapped, so no ids are needed). App closed; the outline is read every 0.5 s for 6 s and
  # the outer display shot the moment the banner shows, with its words logged. A miss shoots the screen and dumps the tree.
  fold 0 portrait; sleep 2
  launch -qaRoute ask-notifications; sleep 3; sim-use tap --label "Allow" --device "$UDID" >/dev/null 2>&1; sleep 2
  vh() { printf '{"Simulator Target Bundle":"%s","aps":{"alert":{"title":"%s","body":"%s"},"sound":"default","interruption-level":"active"}}' "$B" "$1" "$2"; }
  vh "New PS5 update" "No patch notes found yet for Assassin\u2019s Creed Valhalla Update 1.8.0." > "$OUT/valhalla-out.apns"
  vh "Notes added" "Assassin\u2019s Creed Valhalla Update 1.8.0 now has patch notes." > "$OUT/valhalla-notes-added.apns"
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; sz=${size%%-*}
    for p in "$OUT/valhalla-out" "$OUT/valhalla-notes-added" "$(dirname "$0")/notes-arrived" "$(dirname "$0")/release" \
             "$(dirname "$0")/persona/apex-out" "$(dirname "$0")/persona/apex-notes-added"; do
      n=$(basename "$p")-$sz; xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; sleep 3
      sim-use app-state --reset --device "$UDID" >/dev/null 2>&1
      # 123377d missed 2 of 12 AX5 banners although both pushes were delivered (badge "1 new item"): the shot came after the
      # tree read, too late for the tall AX5 banner. Now each poll shoots first and keeps that frame when the tree shows the
      # banner, the poll runs 10 s, and a miss pushes once more before it fails.
      seen=""; for try in 1 2; do
        echo "notesbanner $n push $try: $(xcrun simctl push "$UDID" $B "$p.apns" 2>&1 | tail -1)"
        for k in $(seq 1 20); do xcrun simctl io "$UDID" screenshot --display=1 "$OUT/nb-frame.png" >/dev/null 2>&1
          l=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'NotificationShortLookView' | head -1)
          [ -n "$l" ] && { mv "$OUT/nb-frame.png" "$OUT/$SHA-notesbanner-$n-outer-shot.png"
            xcrun simctl io "$UDID" screenshot --display=1 "$OUT/$SHA-notesbanner-$n-outer-shot-2.png" >/dev/null 2>&1
            sim-use ui --device "$UDID" > "$OUT/$SHA-notesbanner-$n-ui.txt" 2>/dev/null; seen="$l"; break; }; sleep 0.5; done
        [ -n "$seen" ] && break; sleep 8
      done; rm -f "$OUT/nb-frame.png"
      echo "notesbanner $n: ${seen:-no banner in two pushes of 10 s}"
      [ -n "$seen" ] || { xcrun simctl io "$UDID" screenshot --display=1 "$OUT/$SHA-notesbanner-$n-missed-outer-shot.png" >/dev/null 2>&1
        sim-use ui --device "$UDID" > "$OUT/$SHA-notesbanner-$n-missed-ui.txt" 2>/dev/null
        echo "notesbanner $n missed, top of tree: $(head -c 400 "$OUT/$SHA-notesbanner-$n-missed-ui.txt" | tr '\n' ' ')"
        echo "FAIL notesbanner $n: no banner"; FAILED="$FAILED notesbanner-$n"; }
      sleep 8
    done
  done
  xcrun simctl ui "$UDID" content_size large ;;
inline) # bug-inline-video-voiceover-stray-iframe: the inline player, playing, in Closed portrait, Closed landscape and Book. VoiceOver
  # gets one player element; fails the job. The trailer player only: the one update video in the fixtures (dawnwalker@1.1) is
  # refused by YouTube (error 150, run 46049181536), and both players use the same InlineVideoSurface. Each pose starts fresh, so
  # the trailer never reaches its end (it had at 213 s in Book).
  tapl() { echo "tap $1: $(perl -e 'alarm shift; exec @ARGV' 60 sim-use tap --label "$1" --device "$UDID" 2>&1 | head -1)"; sleep "${2:-4}"; }
  # Diagnostic (run 48503182975: attempt 1 found the simulator shut down, attempt 2 hung until the 60-min job limit with no log):
  # every step logs the time and the simulator's state, and is capped at 4 min so the log and trees always upload.
  st() { echo "[$(date -u +%H:%M:%S)] $1: sim $(xcrun simctl list devices 2>/dev/null | grep "$UDID" | grep -oE '\((Booted|Shutdown|Shutting Down|Booting)\)')"; }
  cap() { export OUT SHA B AX5; perl -e 'alarm shift; exec @ARGV' 240 bash -c "$(declare -f); $*" || echo "[$(date -u +%H:%M:%S)] step '$*' ended with $? (240 s cap or error)"; }
  st start
  for p in 0:portrait:1-closed-portrait 0:landscape-left:2-closed-landscape 90:landscape-left:3-book; do
    a=${p%%:*}; rest=${p#*:}; o=${rest%%:*}; n=${rest#*:}
    # Launch, then fold (lessons-qa, 1 Dec: a fold set before launch lands on the outer display); the pose line in -ui.txt is checked.
    fold 0 portrait; sleep 2; st "$n closed"
    launch -qaRoute trailer/dQw4w9WgXcQ/dawnwalker -qaOverlay YES -qaVideoTime YES; sleep 8; st "$n launched"
    fold "$a" "$o"; sleep 4; st "$n folded"
    tapl Play 8; st "$n played"
    cap snap inline trailer-$n; st "$n shot"
  done
  fold 0 portrait
  # snap ran in a capped subshell, so its black-frame mark did not reach FAILED: check the stills here.
  for f in "$OUT/$SHA"-inline-*-shot.png; do [ "$(wc -c < "$f" 2>/dev/null || echo 0)" -ge 20000 ] || { echo "BLACK FRAME: $f"; FAILED="$FAILED black:$(basename "$f")"; }; done
  "$(dirname "$0")/check-inline-player.sh" "$OUT/$SHA"-inline-*-ui.txt || FAILED="$FAILED inline-player" ;;
blocked) # R-12: a video YouTube refuses (IFrame error 150) shows Open in YouTube in every pose, never a full-screen button
  # A turn left over from an earlier scenario can keep the Closed scene in landscape (c46af75): rotate away and back first.
  fold 0 landscape-left; sleep 2; fold 0 portrait; sleep 2
  launch -qaRoute video-blocked/dawnwalker/dawnwalker@1.1 -qaOverlay YES; sleep 6; snap blocked 1-closed-portrait
  fold 0 landscape-left; sleep 3; snap blocked 2-closed-landscape
  fold 180 landscape-left; sleep 3; snap blocked 3-flat-landscape
  fold 90 landscape-left; sleep 3; snap blocked 4-book
  fold 90 portrait; sleep 3; snap blocked 5-tabletop
  # bug-blocked-video-tap-targets (Iris): Closed portrait and Tabletop again at AX5, Open in YouTube a large button that wraps by words.
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  launch -qaRoute video-blocked/dawnwalker/dawnwalker@1.1 -qaOverlay YES; sleep 6
  fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 3; snap blocked 6-tabletop-ax5
  fold 0 landscape-left; sleep 2; fold 0 portrait; sleep 3; snap blocked 7-closed-portrait-ax5
  scroll_end 200,560 200,160 blocked-ax5; snap blocked 8-closed-portrait-ax5-scrolled
  xcrun simctl ui "$UDID" content_size large ;;
companion) # companion-scaffold: Dawnwalker's Companion (guide groups, sample Trophies and Maps rows, Sources footer), five poses, std and AX5
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    # A turn left over from Tabletop kept the cover in landscape (39d2937): rotate away and back first, as blocked does.
    fold 0 landscape-left; sleep 2; fold 0 portrait; sleep 2
    launch -qaRoute gamepage/dawnwalker/companion -qaCompanionLinks YES; sleep 4; snap companion 1-closed-$tag
    scroll_end 233,560 233,160 companion-$tag; snap companion 2-closed-end-$tag
    fold 0 landscape-left; sleep 3; snap companion 3-closed-landscape-$tag
    # Each inner pose from a fresh launch: at AX5 a chain of folds left the sim in the wrong display (31da38a).
    launch -qaRoute gamepage/dawnwalker/companion -qaCompanionLinks YES; fold 180 landscape-left; sleep 4; snap companion 4-flat-$tag
    launch -qaRoute gamepage/dawnwalker/companion -qaCompanionLinks YES; fold 90 landscape-left; sleep 4; snap companion 5-book-$tag
    scroll_end 700,560 700,160 companion-book-$tag; snap companion 6-book-end-$tag
    launch -qaRoute gamepage/dawnwalker/companion -qaCompanionLinks YES; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 4; snap companion 7-tabletop-$tag
  done
  xcrun simctl ui "$UDID" content_size large; fold 0 portrait ;;
browser) # s-07-in-app-browser: Companion's Map row opens the in-app browser (full screen in Closed, form sheet in Open); Book hands off to Safari. std and AX5
  tapRow() { local f; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Map on MapGenie' | head -1 | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  ')
    local x y w h; read -r x y w h <<<"$f"; [ -n "${x:-}" ] || { echo "browser: Map row not found"; return; }
    sim-use tap -x $(python3 -c "print(int($x+$w/2))") -y $(python3 -c "print(int($y+$h/2))") --device "$UDID" >/dev/null 2>&1; sleep 6; }
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    fold 0 landscape-left; sleep 2; fold 0 portrait; sleep 2
    launch -qaRoute gamepage/dawnwalker/companion -qaCompanionLinks YES; sleep 4
    scroll_end 233,560 233,160 browser-$tag; tapRow; snap browser 1-closed-sheet-$tag
    sim-use ios rotate landscape-left --device "$UDID" >/dev/null 2>&1; sleep 4; snap browser 1b-closed-landscape-$tag
    sim-use ios rotate portrait --device "$UDID" >/dev/null 2>&1; sleep 3
    # Inner poses: the route opens the page 30 s after launch, so fold first (launch plus a fold with retries can take 20 s; at 15 s
    # the page opened on the cover display, a5c01c8).
    launch -qaRoute browser; fold 180 landscape-left; sleep 25; snap browser 2-flat-sheet-$tag
    launch -qaRoute browser; fold 90 landscape-left; sleep 25; snap browser 3-book-handoff-$tag
  done
  # Tabletop: the same route hands the page to the default browser (nothing tappable above the fold).
  xcrun simctl ui "$UDID" content_size large
  launch -qaRoute browser; fold 90 portrait; sleep 25; snap browser 4-tabletop-handoff
  fold 0 portrait ;;
browser-unfold) # s-07-in-app-browser, V-3a: fold and unfold with a page open. Closed to Tabletop closes it and opens it in the default browser;
  # Closed to Book and Closed to Open keep it; an Open form sheet folded back to Closed stays. Its own scenario so each browser run fits the 60-minute job (a runner with slow outline reads cancelled 1f23c53's single run).
  tapRow() { local f; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Map on MapGenie' | head -1 | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  ')
    local x y w h; read -r x y w h <<<"$f"; [ -n "${x:-}" ] || { echo "browser-unfold: Map row not found"; return; }
    sim-use tap -x $(python3 -c "print(int($x+$w/2))") -y $(python3 -c "print(int($y+$h/2))") --device "$UDID" >/dev/null 2>&1; sleep 6; }
  xcrun simctl ui "$UDID" content_size large
  # Each step starts with Safari closed, so a still of Safari is this step's handoff, not the last one's. The simulator's hinge
  # jumps to the angle, so the app sees no passing poses here; the unit tests cover the Closed to Open pass through Book.
  # Book first: a fold that fails ends the run, and the Tabletop fold with a page open fails most often on hosted runners (e2cb478).
  for to in "90 landscape-left book" "180 landscape-left open" "90 portrait tabletop"; do
    read -r angle orient name <<<"$to"
    xcrun simctl terminate "$UDID" com.apple.mobilesafari >/dev/null 2>&1
    # -qaHandOffSettle 90: on hosted runners fold() can leave the inner display in Tabletop for 27 s before a retry turns it
    # to Book (763115c browser log: "tabletop ... settled in tabletop" in the Book step). The settle outlasts fold()'s retries,
    # so only the pose it lands in counts, as on a real hinge. The app ships with 0.8 s.
    launch -qaRoute gamepage/dawnwalker/companion -qaCompanionLinks YES -qaHandOffSettle 90; sleep 4
    scroll_end 233,560 233,160 browser-unfold-$name; tapRow; snap browser-unfold 1-closed-before-$name
    fold $angle $orient; sleep 100   # fold() retries until the inner display reports the pose (a bare fold left 0d5f366 on the cover)
    snap browser-unfold 2-unfolded-to-$name
    xcrun simctl spawn "$UDID" log show --last 8m --info --style compact --predicate 'subsystem == "co.codeconnectors.playscribe" AND category == "browser"' 2>/dev/null | grep 'browser:' | sed "s/^/browser-unfold $name: /" | tail -8
  done
  # An Open form sheet folded back to Closed (Quinn, #839): the route opens it 30 s after launch, once the fold has landed.
  xcrun simctl terminate "$UDID" com.apple.mobilesafari >/dev/null 2>&1
  launch -qaRoute browser; fold 180 landscape-left; sleep 25; snap browser-unfold 3-open-sheet
  fold 0 portrait; sleep 6; snap browser-unfold 4-folded-back-to-closed
  fold 0 portrait ;;
tourgate-std|tourgate-ax5|tourgate-std-*|tourgate-ax5-*) # 0.6.0 gate (-closed: only the last two calls, Closed portrait replay and Skip, about 8 min; launch() folds to 0 portrait first): Settings > Replay tour in all six poses (welcome, step 1, step 2, Done), then Skip tour. Fold poses first, cover display last: a landscape launch on the cover left the next folds stuck in the beta 8 gate. The Settings panel is not at the cover display's x, so scroll inside it
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 1
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; return 0; }
  drag7() { local f x y w h cx; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep 'Tour, step' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 0
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}; cx=$(( ${x%.*} + ${w%.*} / 2 ))
    sim-use swipe --from "$cx,$((${y%.*} + ${h%.*} + 150))" --to "$cx,$((${y%.*} + ${h%.*} + 10))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap tourgate "$1"; }
  # Run 49128015813 (Tabletop): straight after the fold sim-use still saw the 466x678 Closed scene on the 669x951 display ("position
  # could not be confirmed"), so every scroll ran downward from y 638, Replay tour was never reached and the "tour" stills were of
  # Settings. Wait for the outline to report the real scene before scrolling, and never swipe downward.
  uisettle() { local k; for k in 1 2 3 4 5 6 7 8; do sim-use ui --device "$UDID" 2>/dev/null | head -1 | grep -q "could not be confirmed" || return 0; sleep 2; done
    echo "tourgate: the outline still reports a stale scene after 16 s"; return 1; }
  # Run 51810501416 (std Tabletop): the scene stayed the 466x678 Closed one after the fold, so Replay was never reached and steps 1 to Done
  # were stills of Settings. One relaunch and fold again (what a stuck fold needs, as in fold()), then fail by name instead of shooting the wrong screen.
  # Run 51824161308 (std Tabletop, 8099f2d): pick, posetip and outer got a valid pose line, Replay and first stayed stale even after a relaunch.
  # So the next recovery folds shut and open again without a relaunch (twice), then relaunches once; every failure prints the fold state, the
  # outline's first lines and the app's process, so the cause is named in the log (blind-fix-limit).
  stalediag() { echo "tourgate stale diag ($1): fold: $(sim-use ios fold --json --device "$UDID" 2>&1 | tr -d '\n' | cut -c1-300)"
    echo "tourgate stale diag ($1): outline: $(sim-use ui --device "$UDID" 2>&1 | head -3 | tr '\n' '|' | cut -c1-300)"
    echo "tourgate stale diag ($1): app: $(xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | grep -c playscribe) entries; display shot sizes: $(xcrun simctl io "$UDID" screenshot --display=3 /tmp/stale-d3.png >/dev/null 2>&1 && sips -g pixelWidth -g pixelHeight /tmp/stale-d3.png 2>/dev/null | tr '\n' ' ')"; }
  settled() { local name=$1 route=$2 k; shift 2
    uisettle && return 0
    stalediag "$name first"
    if [ $# -gt 0 ]; then for k in 1 2; do
      echo "tourgate $name: stale scene, folding shut and open again ($k)"; fold 0 portrait; sleep 3; fold "$@"; sleep 4
      uisettle && return 0; done; fi
    echo "tourgate $name: stale scene, relaunching once"; launch -qaRoute $route $TOURARGS; [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    uisettle && return 0
    stalediag "$name after relaunch"
    echo "FAIL tourgate $name: the scene was still stale after a refold and a relaunch"; FAILED="$FAILED tourgate-$name-stale"; return 1; }
  gate2() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }; settled "$name" settings "$@" || return 0
    for i in $(seq 1 24); do
      # The replay opens one of the demo Library's own games once its history has loaded (bug-338), so give it up to 20 s.
      if tapId replayTour; then for w in 1 2 3 4 5 6 7 8 9 10; do sleep 2; sim-use ui --device "$UDID" 2>/dev/null | grep -qE "Tour, step|tourWelcome" && break 2; done; fi
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      pf=$(echo "$ui" | grep -E '"Settings"|Pause all' | head -2 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()' | tail -1)
      hf=$(echo "$ui" | grep 'Heading  "Settings"' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()')
      read -r W H <<<"$(appsize "$ui")"
      if [ -n "$pf" ]; then px=${pf%%,*}; pw=${pf#* }; pw=${pw%%x*}; cx=$(( ${px%.*} + ${pw%.*} / 2 )); else cx=$((${W:-400} / 2)); fi
      hy=${hf#*,}; hy=${hy%% *}; [ -z "$hy" ] && hy=60
      fy=$((H - 40)); ty=$((${hy%.*} + 150)); [ $((fy - ty)) -ge 100 ] || fy=$((ty + 300))   # always an upward scroll
      sim-use swipe --from "$cx,$fy" --to "$cx,$ty" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    # the replay may open the welcome first: shoot it, then Take the tour
    if sim-use ui --device "$UDID" 2>/dev/null | grep -q "tourWelcome"; then
      sleep 2; snap tourgate "$name-0-welcome"
      sim-use tap --label "Take the tour" --device "$UDID" >/dev/null 2>&1; sleep 4
    fi
    # bug-338: with games in the Library a replay skips the pick-games screen (the -pick step below shoots that).
    if sim-use ui --device "$UDID" 2>/dev/null | grep -q "tourPickSkip"; then
      echo "FAIL tourgate $name: a replay with games in the Library asked for games"; FAILED="$FAILED tourgate-$name-asked"; fi
    sleep 3; snap tourgate "$name-1"
    drag7 "$name-1drag"
    # Tapped by id: the update page under the card has its own "Next" (the notes pager), so a tap by label named two buttons
    # and did nothing (run 53209113725). A step that doesn't follow its tap fails by name, with what the outline held.
    tapId tourNext || echo "tourgate $name: no tourNext to tap"; sleep 1; snap tourgate "$name-2"
    local after; after=$(sim-use ui --device "$UDID" 2>/dev/null)
    echo "$after" | grep -q "#tourDone" || { echo "FAIL tourgate $name: step 2 did not follow Next: $(echo "$after" | grep -E 'Tour, step|#tour|"Next' | cut -c1-120 | tr '\n' ';')"; FAILED="$FAILED tourgate-$name-step2"; }
    drag7 "$name-2drag"
    tapId tourDone || echo "tourgate $name: no tourDone to tap"; sleep 1; snap tourgate "$name-3-done"
    # Done says "That's the tour." for 4 s, then the outer cover notice comes (run 53216011799 shot it twice for the offer): Not now,
    # scrolled to where it is below the screen, then the offer.
    sleep 6; snap tourgate "$name-3b-notice"
    local nu nf nW nH nx ny i was=
    for i in 1 2 3 4 5 6 7 8 9; do
      nu=$(sim-use ui --device "$UDID" 2>/dev/null); echo "$nu" | grep -q "#outerNoticeLine" || break
      read -r nW nH <<<"$(appsize "$nu")"
      nf=$(echo "$nu" | grep "#outerNoticeNotNow" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()')
      ny=${nf#*,}; ny=${ny%% *}; ny=${ny%.*}
      # Closed's sheet ends some 40 pt above the window's edge, so a button just inside the window can still be cut by it (run
      # 53229344670 tapped it there and nothing happened): scroll on until it is well clear, or until the page stops moving.
      if [ -n "$nf" ] && [ "$ny" -gt 0 ] && { [ $((ny + 110)) -le "${nH:-600}" ] || [ "$ny" = "$was" ]; }; then tapId outerNoticeNotNow; was=; continue; fi
      was=$ny
      nx=$(echo "$nu" | grep "#outerNoticeLine" | head -1 | grep -o '([0-9]*' | tr -d '('); nx=$(( ${nx:-28} + 100 ))
      # Inside the sheet: in Book it ends at 85 % of the height, so a swipe from there missed it (run 53234535986). Tabletop scrolls below the fold.
      local sy0=62 sy1=32; case "$name" in *tabletop*) sy0=85 sy1=60;; esac
      sim-use swipe --from "$nx,$(( ${nH:-600} * sy0 / 100 ))" --to "$nx,$(( ${nH:-600} * sy1 / 100 ))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    # bug-339, bug-341: once those have gone, the Library's alerts offer is whole on the first screen, with no scroll.
    sleep 3; snap tourgate "$name-4-offer"
    local of; of=$(ls "$OUT/$SHA-tourgate-$name-4-offer-"*-ui.txt 2>/dev/null | head -1)
    if grep -q '"Turn on alerts"' "$of" 2>/dev/null && grep -q '"Not now"' "$of"; then echo "PASS tourgate $name: the alerts offer is in the outline after Done: $(grep -E '"(Turn on alerts|Not now)"|Know when your' "$of" | grep -o '([0-9, x-]*)' | tr '\n' ' ')"
    else echo "FAIL tourgate $name: no alerts offer on the first screen after Done"; FAILED="$FAILED tourgate-$name-offer"; fi; }
  skipgate() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }; settled "$name" settings "$@" || return 0
    for i in $(seq 1 24); do
      # The replay opens one of the demo Library's own games once its history has loaded (bug-338), so give it up to 20 s.
      if tapId replayTour; then for w in 1 2 3 4 5 6 7 8 9 10; do sleep 2; sim-use ui --device "$UDID" 2>/dev/null | grep -qE "Tour, step|tourWelcome" && break 2; done; fi
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      pf=$(echo "$ui" | grep -E '"Settings"|Pause all' | head -2 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()' | tail -1)
      hf=$(echo "$ui" | grep 'Heading  "Settings"' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()')
      read -r W H <<<"$(appsize "$ui")"
      if [ -n "$pf" ]; then px=${pf%%,*}; pw=${pf#* }; pw=${pw%%x*}; cx=$(( ${px%.*} + ${pw%.*} / 2 )); else cx=$((${W:-400} / 2)); fi
      hy=${hf#*,}; hy=${hy%% *}; [ -z "$hy" ] && hy=60
      fy=$((H - 40)); ty=$((${hy%.*} + 150)); [ $((fy - ty)) -ge 100 ] || fy=$((ty + 300))   # always an upward scroll
      sim-use swipe --from "$cx,$fy" --to "$cx,$ty" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    sleep 3
    if sim-use ui --device "$UDID" 2>/dev/null | grep -q "tourWelcome"; then sim-use tap --label "Skip" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate "$name-skip-welcome"
    else sim-use tap --label "Skip tour" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate "$name-skip-tour"; fi; }
  # Per-pose runs (Sprint 3 retro): tourgate-<std|ax5>-<pose> shoots one pose. Run 49128015813: the build took about 19 min, a pose
  # 10 to 13 min and a Skip 3 to 6 min, so one dispatch fits two poses at most. tourgate-<std|ax5> is the full sweep (often too long for one
  # job: runs 48878697500, 48878693606) and tourgate-<std|ax5>-closed is Closed portrait plus its Skip.
  rest=${s#tourgate-}; z=${rest%%-*}; pose=${rest#"$z"}; pose=${pose#-}
  if [ "$z" = ax5 ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; else TOURARGS=""; fi
  # tourcheck NAME: the replay must have put the tour on screen at step 1 and reached the Done still; a pose that fell through
  # (replay never found, a tap that missed) fails by name instead of passing on stills of Settings.
  tourcheck() { local u1; u1=$(ls "$OUT/$SHA-tourgate-$1-1-"*-ui.txt 2>/dev/null | head -1)
    { [ -n "$u1" ] && grep -q "Tour, step" "$u1"; } || { echo "FAIL tourgate $1: the tour was not on screen at step 1"; FAILED="$FAILED tourgate-$1-step1"; }
    ls "$OUT/$SHA-tourgate-$1-3-done-"*-shot.png >/dev/null 2>&1 || { echo "FAIL tourgate $1: no Done still"; FAILED="$FAILED tourgate-$1-done"; }; }
  skipcheck() { local u; u=$(ls "$OUT/$SHA-tourgate-$1-skip-"*-ui.txt 2>/dev/null | head -1)
    { [ -n "$u" ] && ! grep -q "Tour, step" "$u"; } || { echo "FAIL tourgate $1: the tour still showed after Skip (or no Skip still)"; FAILED="$FAILED tourgate-$1-skip"; }; }
  # Each pose and each Skip checks the time left first (TOUR_POSE_S, default 17 min; TOUR_SKIP_S 7 min), so a sweep is cut between poses, never inside one.
  # Once a pose is cut, the rest of the sweep is cut with it (named), so a sweep never skips a pose and shoots a later one.
  # s-tour-b-07: each tour step of 0.8 as its own named still, checked by check_tour_step.py: the step's controls are on screen (a missing step
  # fails by name), in Tabletop nothing tappable starts above the fold, in Book nothing tappable crosses the hinge. Steps: pick games
  # (tour/pick/selected), first update with its tip and alerts card (tour/first), the pose prompt or tip of that pose (tour/pose, Closed,
  # Book and Tabletop only: the other poses show none), the outer cover notice (tour/outer). Replay and Skip tour are gate2 and skipgate above.
  stepgate() { local name=$1 route=$2 req=$3 u pz=other; shift 3
    case "$name" in *-tabletop-*) pz=tabletop;; *-book-*) pz=book;; esac
    launch -qaRoute $route $TOURARGS; [ $# -gt 0 ] && { fold "$@"; sleep 3; }; settled "$name" "$route" "$@" || return 0; sleep 2; snap tourgate "$name"
    u=$(ls "$OUT/$SHA-tourgate-$name-"*-ui.txt 2>/dev/null | head -1)
    if [ -z "$u" ]; then echo "FAIL tourgate $name: no outline was written"; FAILED="$FAILED tourgate-$name"
    else python3 "$(dirname "$0")/check_tour_step.py" "$u" "$name" "$pz" $req || FAILED="$FAILED tourgate-$name"; fi
    # SCROLLREQ: the controls that sit further down the page (the alerts card under the tip at the largest text, run 51797220258): one swipe
    # up in the page, a second still, and the same check on those ids. Never two ways to pass: a step whose card is missing fails here.
    local need="" id; for id in ${SCROLLREQ:-}; do case "$id" in *"<"*) continue;; esac; grep -q "#$id " "$u" 2>/dev/null || need=1; done
    if [ -z "$need" ] && [ -n "${SCROLLREQ:-}" ]; then echo "PASS $name: ${SCROLLREQ// /, } on screen without a scroll"
    elif [ -n "${SCROLLREQ:-}" ]; then
      # A short scroll: the page's outline keeps what has scrolled under the stage, so a long one reads as controls above the fold (the
      # scrolled check does not apply the fold rule for that reason).
      # Up to 10 swipes of 200 pt until the first id shows (run 51824163443, AX5: the card's words are 269 pt tall, so one swipe left its buttons below the edge;
      # run 51929064062, AX5 Closed portrait: the alerts card and the outer notice's last lines sit 500 pt and more down). The swipe stays inside the
      # 678 pt cover display (y 620 to 420). An "A<B" token is an order rule for the checker, not an id to wait for.
      # Every id has to show (run 51940988176: the loop stopped at "Turn on alerts" and "Not now" sat just below it). The swipe starts mid-screen
      # (y 450 to 170): run 51940988176's ten swipes from y 620 left the outer notice exactly where it was, so the diagnostic below prints where
      # its first lines sit before and after the swipes.
      local sw all before after; before=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E '#outerNoticeLine0|#tourAlertsTurnOn|Heading' | head -2 | cut -c1-140 | tr '\n' '|')
      # The outer notice is on the right page in Book, so a swipe at x 200 scrolled nothing there (run 53234535986): start over its own words.
      local sx; sx=$(grep "#outerNoticeLine" "$u" | head -1 | grep -o '([0-9]*' | tr -d '('); sx=$(( ${sx:-100} + 100 ))
      for sw in 1 2 3 4 5 6 7 8 9 10; do
        sim-use swipe --from "$sx,380" --to "$sx,150" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2
        all=1; local o; o=$(sim-use ui --device "$UDID" 2>/dev/null); for id in $SCROLLREQ; do case "$id" in *"<"*) continue;; esac; echo "$o" | grep -q "#$id " || all=""; done
        [ -n "$all" ] && break
      done
      after=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E '#outerNoticeLine0|#tourAlertsTurnOn|Heading' | head -2 | cut -c1-140 | tr '\n' '|')
      echo "scroll diag $name: $sw swipes; before: $before after: $after"
      snap tourgate "$name-scrolled"
      u=$(ls "$OUT/$SHA-tourgate-$name-scrolled-"*-ui.txt 2>/dev/null | head -1)
      if [ -z "$u" ]; then echo "FAIL tourgate $name-scrolled: no outline was written"; FAILED="$FAILED tourgate-$name-scrolled"
      else python3 "$(dirname "$0")/check_tour_step.py" "$u" "$name-scrolled" other $SCROLLREQ || FAILED="$FAILED tourgate-$name-scrolled"; fi
    fi; }
  tourflow() { local name=$1; shift
    stepgate "$name-pick" tour/pick/selected "tourPickSearch tourPickAdd tourPickSkip tourPickSkipTour" "$@"
    stepgate "$name-first" tour/first "tourNext tourSkipTour" "$@"
    stepgate "$name-second" tour/2 "tourDone" "$@"
    case "$name" in
      # bug-227: Not now is always inside the screen in Closed (a button at y 845 on a 678 pt screen cannot be tapped).
      *-closed-*) TOUR_WITHIN=1 stepgate "$name-posetip" tour/pose/prompt "poseTipButton" "$@" ;;
      *-book) stepgate "$name-posetip" tour/pose/book "poseTipButton" "$@" ;;
      *-tabletop) stepgate "$name-posetip" tour/pose/tabletop "poseTipButton" "$@" ;;
    esac
    # bug-226: all three warning lines are on the page, and from AX1 the last one sits above Turn on, so it is read before either button can be tapped.
    # At AX5 the notice is one scroll, so only the top of it is in the first outline: the first lines there, the rest and the order in the scrolled one.
    case "$name" in
      ax5-*) SCROLLREQ="outerNoticeLine2 outerNoticeTurnOn outerNoticeNotNow outerNoticeLine2<outerNoticeTurnOn" stepgate "$name-outer" tour/outer "outerNoticeLine0" "$@" ;;
      *) stepgate "$name-outer" tour/outer "outerNoticeLine0 outerNoticeLine1 outerNoticeLine2 outerNoticeTurnOn outerNoticeNotNow" "$@" ;;
    esac; }
  tpose() { local name=$1; shift; [ -n "$CUT" ] && { CUT="$CUT $s:$name"; return 0; }; timeleft "${TOUR_POSE_S:-1020}" "$s:$name" || return 0
    gate2 "$name" "$@"; tourcheck "$name"; tourflow "$name" "$@"; echo "tourgate $name: done at $(( $(date +%s) - T0 )) s"; }
  tskip() { local name=$1; shift; [ -n "$CUT" ] && { CUT="$CUT $s:$name-skip"; return 0; }; timeleft "${TOUR_SKIP_S:-420}" "$s:$name-skip" || return 0
    skipgate "$name" "$@"; skipcheck "$name"; }
  # Fold poses first, the cover display's two last: nothing a cover launch left behind can then reach a fold.
  case "$pose" in
    "") tpose "$z-book" 90 landscape-left; tpose "$z-open-landscape" 180 landscape-left; tpose "$z-tabletop" 120 portrait
        tpose "$z-open-portrait" 180 portrait; TOURARGS="$TOURARGS -qaOrientation landscape" tpose "$z-closed-landscape"
        tpose "$z-closed-portrait"; tskip "$z-tabletop" 120 portrait; tskip "$z-closed-portrait" ;;
    closed) tpose "$z-closed-portrait"; tskip "$z-closed-portrait" ;;
    book) tpose "$z-book" 90 landscape-left ;;
    open-landscape) tpose "$z-open-landscape" 180 landscape-left ;;
    tabletop) tpose "$z-tabletop" 120 portrait; tskip "$z-tabletop" 120 portrait ;;
    open-portrait) tpose "$z-open-portrait" 180 portrait ;;
    closed-landscape) TOURARGS="$TOURARGS -qaOrientation landscape" tpose "$z-closed-landscape" ;;
    closed-portrait) tpose "$z-closed-portrait"; tskip "$z-closed-portrait" ;;
    *) echo "FAIL unknown tour pose '$pose' in $s (book open-landscape tabletop open-portrait closed-landscape closed-portrait closed)"; FAILED="$FAILED unknown:$s" ;;
  esac ;;
welcomegate-std|welcomegate-ax5) # 0.6.0 gate: the first-run welcome card (tour/welcome) in six poses, then Skip. Fold poses first, with a settle before each fold.
  if [ "$s" = welcomegate-ax5 ]; then ex="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else ex=""; z=std; fi
  launch -qaRoute tour/welcome $ex; fold 90 landscape-left; sleep 4; snap welcomegate $z-book
  launch -qaRoute tour/welcome $ex; fold 180 landscape-left; sleep 4; snap welcomegate $z-open-landscape
  launch -qaRoute tour/welcome $ex; fold 120 portrait; sleep 4; snap welcomegate $z-tabletop
  launch -qaRoute tour/welcome $ex; fold 180 portrait; sleep 4; snap welcomegate $z-open-portrait
  sim-use tap --label "Skip" --device "$UDID" >/dev/null 2>&1; sleep 4; snap welcomegate $z-open-portrait-after-skip
  launch -qaRoute tour/welcome $ex -qaOrientation landscape; sleep 4; snap welcomegate $z-closed-landscape
  launch -qaRoute tour/welcome $ex; sleep 4; snap welcomegate $z-closed-portrait ;;
foldfails) # oia-0130-04 self-test: a pose the harness cannot produce must fail the run, never carry on in the wrong pose.
  # "not-a-real-orientation" can never be the orientation the inner display reports, so fold must give up after 3 tries and exit 1.
  # The check passes only if it did; if fold ever returns 0 here the scenario fails.
  fold_out=$( ( FOLD_RECOVER=0; fold 90 not-a-real-orientation ) 2>&1 ); fold_rc=$?
  echo "$fold_out" | tail -5
  if [ "$fold_rc" -ne 0 ] && echo "$fold_out" | grep -q "FOLD FAILED"; then echo "PASS foldfails: an unreachable pose failed (exit $fold_rc)"
  else echo "FAIL foldfails: fold returned $fold_rc for an unreachable pose"; FAILED="$FAILED foldfails"; fi
  fold 0 portrait ;;
fsxctest) # bug-071: XCUITest taps (sim-use taps did not reach the bands after the turn): enter, band tap, Exit, in Closed
  # The landscape case runs on its own after a landscape fold: XCUIDevice's orientation alone left the Duo's cover display
  # portrait (run 46107453270).
  fsx() { local name=$1; shift; xcodebuild test -project ios/Playscribe.xcodeproj -scheme PlayscribeUI -destination "id=$UDID" -derivedDataPath build/dd-ui \
    "$@" -resultBundlePath "$OUT/fsxctest-$name.xcresult" CODE_SIGNING_ALLOWED=NO > "$OUT/fsxctest-$name.log" 2>&1; local rc=$?
    echo "fsxctest $name exit $rc"; grep -E 'qaFullScreen|qaBands|videoExitFullScreen frame|window after|error:|Test Case|\*\* TEST' "$OUT/fsxctest-$name.log" | cut -c1-400
    [ $rc -eq 0 ] || FAILED="$FAILED fsxctest-$name"; }
  fold 0 portrait
  fsx portrait -only-testing:PlayscribeUITests/FullScreenVideoTests -skip-testing:PlayscribeUITests/FullScreenVideoTests/testExitStaysAfterAutoHideFromLandscape
  fold 0 landscape-left; sleep 3
  fsx landscape -only-testing:PlayscribeUITests/FullScreenVideoTests/testExitStaysAfterAutoHideFromLandscape
  fold 0 portrait ;;
newest) # bug-072: Dawnwalker left on Gallery, relaunch, open it from its Library tile: What's new, Closed portrait and Open portrait
  tapTile() { local f; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep 'The Blood of Dawnwalker, last' | head -1 | grep -o '([0-9.,]* [0-9.x]*)' | tr -d '()'); local x y w h; x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; }
  launch -qaRoute gamepage/dawnwalker/gallery; snap newest 1-closed-left-on-gallery
  sleep 2; xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; xcrun simctl launch "$UDID" $B >/dev/null; sleep 14
  snap newest 2-closed-relaunched-library; tapTile; snap newest 3-closed-game-opened
  xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; xcrun simctl launch "$UDID" $B >/dev/null; sleep 8
  fold 180 portrait; sleep 3; snap newest 4-open-portrait-library; tapTile; snap newest 5-open-portrait-game-opened ;;
noart) # bug-076: no-hero-art game (Tomb Raider: Catalyst, 381234): the thumbnail stays left of the rail strip in Closed
  launch -qaRoute index-game/381234; sleep 6; snap noart 1-portrait
  launch -qaRoute index-game/381234 -qaOrientation landscape; sleep 6; snap noart 2-landscape
  launch -qaRoute index-game/381234 -UIPreferredContentSizeCategoryName $AX5; sleep 6; snap noart 3-portrait-ax5
  launch -qaRoute index-game/381234 -qaAppearance dark; sleep 6; snap noart 4-portrait-dark
  launch -qaRoute index-game/381234 -qaAppearance dark -qaOrientation landscape; sleep 6; snap noart 5-landscape-dark
  launch -qaRoute index-game/381234 -qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5; sleep 6; snap noart 6-landscape-ax5
  launch -qaRoute index-game/381248; sleep 6; snap noart 7-other-portrait
  launch -qaRoute index-game/381248 -qaOrientation landscape; sleep 6; snap noart 8-other-landscape ;;
reported744) # copy-update-list-year-and-reported: "Reported as 01.006.000 on PS5" with "Version number not confirmed by the publisher." on the update page (Closed
  # portrait and landscape, std and AX5, dark), the game page row, and the Tabletop stage
  launch -qaRoute ps5-state/dawnwalker/live-reported; sleep 6; snap reported744 1-update-portrait
  launch -qaRoute ps5-state/dawnwalker/live-reported -qaOrientation landscape; sleep 6; snap reported744 2-update-landscape
  launch -qaRoute ps5-state/dawnwalker/live-reported -UIPreferredContentSizeCategoryName $AX5; sleep 6; snap reported744 3-update-portrait-ax5
  launch -qaRoute ps5-state/dawnwalker/live-reported -qaAppearance dark; sleep 6; snap reported744 4-update-portrait-dark
  launch -qaRoute gamepage/dawnwalker; sleep 6; snap reported744 5-gamepage-row
  launch -qaRoute ps5-state/dawnwalker/live-reported -qaOverlay YES; sleep 6; snap reported744 7-overlay-tappable-frames
  launch -qaRoute ps5-state/dawnwalker/live-reported; sleep 6; fold 120 portrait; sleep 4; snap reported744 6-tabletop ;;
asof154) # bug-154: Details reads "Status as of <date>" directly under Status, never a second "Checked" (Closed std and AX5, Likely on PS5 row)
  # The likely152 walk (proved at AX5): step until Details is mid-screen, settle, tap until a Status row exists, then step until
  # "Status as of" is mid-screen. Each tap logs the Details y and whether the rows exist, so a miss names its cause.
  y154() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1 | sed -E 's/.*\(-?[0-9.]+,(-?[0-9.]+) .*/\1/'; }
  mid154() { local y; y=$(y154 "$1"); [ -n "$y" ] && awk -v y="$y" -v lo="$2" -v hi="$3" 'BEGIN{exit !(y>lo && y<hi)}'; }
  for c in std ax5; do
    if [ $c = std ]; then launch -qaRoute ps5-state/dawnwalker/live-assumed/stale; else launch -qaRoute ps5-state/dawnwalker/live-assumed/stale -UIPreferredContentSizeCategoryName $AX5; fi
    sleep 6; snap asof154 1-top-$c
    for i in $(seq 1 20); do mid154 'Button +"Details"' 140 420 && break
      sim-use swipe --from 233,500 --to 233,360 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1; done
    sleep 3
    for i in 1 2 3; do
      echo "asof154 $c: Details at y=$(y154 'Button +"Details"'); tap $i: $(sim-use tap --label "Details" --device "$UDID" 2>&1 | head -1)"; sleep 3
      echo "asof154 $c: after tap $i, Status rows: $(sim-use ui --device "$UDID" 2>/dev/null | grep -cE 'StaticText +"Status')"
      # Break on any Status row: at AX5 (run 49734300871) tap 2 opened Details with only "Status" listed yet, and tap 3 closed it again.
      [ -n "$(y154 'StaticText +"Status')" ] && break
    done
    sleep 2; echo "asof154 $c: rows now: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'StaticText +"Status' | cut -c1-80 | tr '\n' ';')"
    for i in $(seq 1 10); do mid154 'StaticText +"Status as of"' 140 480 && break
      sim-use swipe --from 233,500 --to 233,400 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1; done
    echo "asof154 $c: Status as of at y=$(y154 'StaticText +"Status as of"'), Checked rows: $(sim-use ui --device "$UDID" 2>/dev/null | grep -c 'StaticText +"Checked"$')"
    snap asof154 2-details-$c
  done ;;
likely152) # bug-152: "Likely on PS5" for assumed and pending rows, and the Details Status sentence (Iris: Closed std and AX5)
  # Swipe down in small steps until the Details button sits mid-screen, open it once, then keep stepping until the Status row is
  # mid-screen. The tree also lists off-screen items with their y, so read the y rather than whether a label appears.
  y152() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1 | sed -E 's/.*\(-?[0-9.]+,(-?[0-9.]+) .*/\1/'; }
  mid152() { local y; y=$(y152 "$1"); [ -n "$y" ] && awk -v y="$y" 'BEGIN{exit !(y>140 && y<420)}'; }
  details152() { local i
    for i in $(seq 1 20); do mid152 'Button +"Details"' && break
      sim-use swipe --from 233,500 --to 233,360 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1; done
    # Let the scroll settle first: a tap during the swipe's momentum only stops the scroll (AX5, run 49692970171).
    sleep 3
    for i in 1 2 3; do
      echo "likely152 $1: Details at y=$(y152 'Button +"Details"'); tap $i: $(sim-use tap --label "Details" --device "$UDID" 2>&1 | head -1)"; sleep 3
      [ -n "$(y152 'StaticText +"Status"')" ] && break
    done
    for i in $(seq 1 10); do mid152 'StaticText +"Status"' && { echo "likely152 $1: Status row at y=$(y152 'StaticText +"Status"')"; return 0; }
      sim-use swipe --from 233,500 --to 233,400 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1; done
    echo "likely152 $1: Status row NOT mid-screen (y=$(y152 'StaticText +"Status"'))"; }
  for st in assumed pending; do
    launch -qaRoute ps5-state/dawnwalker/live-$st; sleep 6; snap likely152 $st-1-top-std
    details152 "$st std"; snap likely152 $st-2-details-std
    launch -qaRoute ps5-state/dawnwalker/live-$st -UIPreferredContentSizeCategoryName $AX5; sleep 6; snap likely152 $st-3-top-ax5
    details152 "$st ax5"; snap likely152 $st-4-details-ax5
  done ;;
lead22) # bug-156 item 22 (Iris): at AX3+ the newest update leads the one-column game page, search and Mark n read after it: FC 27 and Apex, Closed std + AX5, Tabletop AX5, Open portrait AX5
  l22() { echo "lead22 $1: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E '#newestInPlace|Search notes|Mark [0-9]+ read|Out on PS5|Likely on PS5|#releaseTitle' | cut -c1-120 | tr '\n' ';')"; }
  for g in 408819 114795; do
    launch -qaRoute add-via-search/$g; sleep 30; l22 "$g closed std"; snap lead22 $g-1-closed-std
    launch -qaRoute add-via-search/$g -UIPreferredContentSizeCategoryName $AX5; sleep 30; l22 "$g closed ax5"; snap lead22 $g-2-closed-ax5
    launch -qaRoute add-via-search/$g -qaOrientation portrait -UIPreferredContentSizeCategoryName $AX5; fold 90 portrait; sleep 30; l22 "$g tabletop ax5"; snap lead22 $g-3-tabletop-ax5
  done
  launch -qaRoute add-via-search/408819 -qaOrientation portrait -UIPreferredContentSizeCategoryName $AX5; fold 180 portrait; sleep 30; l22 "408819 open portrait ax5"; snap lead22 408819-4-openportrait-ax5 ;;
pill158) # bug-158 (Iris A): the N-7 pill sits 8 pt above the pinned alerts offer, never over its buttons (Closed std + AX5, Tabletop std); in Tabletop it stays below the fold
  pf158() { echo "pill158 $1: pill $(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 'newOnPS5Pill' | grep -o '([0-9, x]*)') | offer $(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 'alertsOffer' | grep -o '([0-9, x]*)') | buttons $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Turn on|Not now' | grep -o '([0-9, x]*)' | tr '\n' ' ')"; }
  launch -qaRoute add-game-offer/pill; sleep 7; pf158 "closed std"; snap pill158 1-closed-std
  launch -qaRoute add-game-offer/pill -UIPreferredContentSizeCategoryName $AX5; sleep 7; pf158 "closed ax5"; snap pill158 2-closed-ax5
  launch -qaRoute add-game-offer/pill -qaOrientation portrait; fold 90 portrait; sleep 9; pf158 "tabletop std"; snap pill158 3-tabletop-std
  # Iris: at AX sizes in Tabletop the offer sits in the page (bug-135), so the pill stays at the bottom edge and the page ends above it.
  launch -qaRoute add-game-offer/pill -qaOrientation portrait -UIPreferredContentSizeCategoryName $AX5; fold 90 portrait; sleep 9; snap pill158 4-tabletop-ax5 ;;
check159) # bug-159: the Outer display check in Settings after the Duo was opened (Closed std + AX5): the answer line and each row, whole words
  c159() { echo "check159 $1: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Answer|Cause|Offered now|Ever offered|Cover drew|Registered|Screens with' | cut -c1-160 | tr '\n' ';')"; }
  # Swipe until the section's header sits in the top part of the screen (small swipes, so it stops there), then shoot the
  # answer and the first rows; a second shot after more swipes shows the rest and Copy.
  tocheck() { local i y; for i in $(seq 1 60); do y=$(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 -E 'OUTER DISPLAY CHECK|Outer display check' | grep -o '([0-9-]*,[0-9-]*' | cut -d, -f2); [ -n "$y" ] && [ "$y" -le 220 ] && break; sim-use swipe --from 233,560 --to 233,400 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 0.8; done; echo "tocheck: header y=${y:-none} after $i"; sleep 2; }
  torest() { local i; for i in $(seq 1 20); do sim-use ui --device "$UDID" 2>/dev/null | grep -q 'Copy these lines' && break; sim-use swipe --from 233,560 --to 233,300 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 0.8; done; sleep 2; }
  for c in std ax5; do
    ax=""; [ $c = ax5 ] && ax="-UIPreferredContentSizeCategoryName $AX5"
    launch -qaRoute settings $ax; fold 180 portrait; sleep 30; fold 0 portrait; sleep 4; tocheck; c159 "closed $c"; snap check159 1-closed-$c; torest; c159 "closed $c rest"; snap check159 2-closed-$c-rest
  done ;;
likelypill) # copy-alert-steam-only-likely-on-ps5: an update seen only on Steam holds the pill "New update, likely on PS5: …" (Closed std and AX5, Book std); whole words, clear of the rail
  for c in std ax5; do
    if [ $c = std ]; then launch -qaRoute pill/likely; else launch -qaRoute pill/likely -UIPreferredContentSizeCategoryName $AX5; fi
    sleep 6; echo "likelypill $c: $(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 'likely on PS5' | cut -c1-160)"; snap likelypill 1-closed-$c
  done
  launch -qaRoute pill/likely; fold 120 landscape-left; sleep 9; echo "likelypill book: $(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 'likely on PS5' | cut -c1-160)"; snap likelypill 2-book-std ;;
offerwords) # copy-alerts-offer-and-about-wording + copy-alerts-promise-vs-14-hours-setting: the alerts offer ("Know when your games update on PS5") and the hourly card ("Check your games every hour?" + the 14 hours line), Closed std + AX5, Tabletop std + AX5
  # Small swipes until the card's heading (or, for the offer, its first button) sits in the top part of the screen, so the whole card shows.
  tocard() { local i y; for i in $(seq 1 14); do y=$(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 -E "$1" | grep -o '([0-9]*,[0-9]*' | cut -d, -f2); [ -n "$y" ] && [ "$y" -ge "${4:-0}" ] && [ "$y" -le "$3" ] && break; sim-use swipe --from "$2" --to "${2%,*},$(( ${2#*,} - 160 ))" --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1.5; done; echo "tocard $1: y=${y:-none} after $i"; }
  ow() { echo "offerwords $1: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Know when|One alert|every hour|14 hours|Turn on|Not now' | cut -c1-120 | tr '\n' ';')"; }
  for c in std ax5; do
    ax=""; [ $c = ax5 ] && ax="-UIPreferredContentSizeCategoryName $AX5"
    launch -qaRoute add-game-offer $ax; sleep 6; ow "offer closed $c"; snap offerwords 1-offer-closed-$c
    launch -qaRoute add-game-offer -qaOrientation portrait $ax; fold 90 portrait; sleep 9; [ $c = ax5 ] && tocard 'Know when your games' 300,880 700 545; ow "offer tabletop $c"; snap offerwords 2-offer-tabletop-$c
    launch -qaRoute keep-current $ax; sleep 6; tocard 'Check your games every hour' 120,640 250; ow "keep closed $c"; snap offerwords 3-keep-closed-$c
    launch -qaRoute keep-current -qaOrientation portrait $ax; fold 90 portrait; sleep 9; tocard 'Check your games every hour' 300,880 700 545; ow "keep tabletop $c"; snap offerwords 4-keep-tabletop-$c
  done ;;
src150) # bug-150 + bug-156 items 1, 21, 22: a sourceless game says "can't get PS5 updates" (CoD page and tile), the CoD line shows on Closed's first screen at AX5, Apex's title without its repeated game name, FC 27's first screen (Closed std + AX5, Tabletop AX5)
  ui150() { echo "src150 $1: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'can.t get PS5|isn.t tracking|Out on PS5 since|Latest Update|Apex Legends:' | cut -c1-140 | tr '\n' ';')"; }
  for c in std ax5; do
    ax=""; [ $c = ax5 ] && ax="-UIPreferredContentSizeCategoryName $AX5"
    launch -qaRoute add-via-search/403310 $ax; sleep 45; ui150 "cod page $c"; snap src150 1-cod-page-$c
    launch -qaRoute add-via-search/403310/library $ax; sleep 45; ui150 "cod library $c"; snap src150 2-cod-library-$c
    launch -qaRoute no-notes-page/dawnwalker/nosource $ax; sleep 6; ui150 "nosource page $c"; snap src150 3-nosource-page-$c
    launch -qaRoute add-via-search/114795 $ax; sleep 30; ui150 "apex page $c"; snap src150 4-apex-page-$c
    launch -qaRoute add-via-search/408819 $ax; sleep 30; ui150 "fc27 page $c"; snap src150 5-fc27-page-$c
  done
  launch -qaRoute add-via-search/114795 -qaOrientation portrait -UIPreferredContentSizeCategoryName $AX5; fold 90 portrait; sleep 30; ui150 "apex tabletop ax5"; snap src150 6-apex-tabletop-ax5 ;;
kc155) # bug-155: the "Check your games every hour?" card (N-9) after the tiles in every pose, so the first tile row and its captions stay whole (Tabletop and Book std + AX5, Closed std)
  kf155() { echo "kc155 $1: card $(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 '#keepCurrentCard' | grep -o '([0-9, x]*)') | games $(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 '#libraryGames' | grep -o '([0-9, x]*)') | first tile $(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 '#lib-' | grep -o '([0-9, x]*)')"; }
  launch -qaRoute keep-current; sleep 6; kf155 "closed std"; snap kc155 1-closed-std
  launch -qaRoute keep-current -qaOrientation portrait; fold 90 portrait; sleep 9; kf155 "tabletop std"; snap kc155 2-tabletop-std
  scroll_end 300,900 300,520 tabletop; kf155 "tabletop std end"; snap kc155 3-tabletop-std-end
  launch -qaRoute keep-current -qaOrientation portrait -UIPreferredContentSizeCategoryName $AX5; fold 90 portrait; sleep 9; kf155 "tabletop ax5"; snap kc155 4-tabletop-ax5
  launch -qaRoute keep-current; fold 120 landscape-left; sleep 9; kf155 "book std"; snap kc155 5-book-std
  launch -qaRoute keep-current -UIPreferredContentSizeCategoryName $AX5; fold 120 landscape-left; sleep 9; kf155 "book ax5"; snap kc155 6-book-ax5 ;;
norun143) # bug-143: six newest updates with no notes read as one line over the update list (Closed std and AX5, Book std)
  yid143() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1 | sed -E 's/.*\(-?[0-9.]+,(-?[0-9.]+) .*/\1/'; }
  to143() { local i y; for i in $(seq 1 25); do y=$(yid143 '#noNotesRunLine')
      [ -n "$y" ] && awk -v y="$y" 'BEGIN{exit !(y>130 && y<300)}' && { echo "norun143 $1: run line at y=$y after $i steps"; sleep 2; return 0; }
      sim-use swipe --from 233,520 --to 233,380 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1; done
    echo "norun143 $1: run line NOT mid-screen (y=$(yid143 '#noNotesRunLine'))"; }
  launch -qaRoute no-notes-run/dawnwalker; sleep 6; snap norun143 1-closed-std-top
  to143 "closed std"; snap norun143 2-closed-std-run
  launch -qaRoute no-notes-run/dawnwalker -UIPreferredContentSizeCategoryName $AX5; sleep 6; snap norun143 3-closed-ax5-top
  to143 "closed ax5"; snap norun143 4-closed-ax5-run
  launch -qaRoute no-notes-run/dawnwalker; fold 120 landscape-left; sleep 9; snap norun143 5-book-std ;;
bug090) # bug-090: Closed landscape rail clear of the status area, game page and update page, std, AX5 and dark, settled frames
  for g in minecraft dawnwalker; do
    launch -qaRoute gamepage/$g -qaOrientation landscape; snap bug090 $g-landscape
    launch -qaRoute gamepage/$g -qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5; snap bug090 $g-landscape-ax5
  done
  launch -qaRoute gamepage/dawnwalker -qaOrientation landscape -qaAppearance dark; snap bug090 dawnwalker-landscape-dark
  launch -qaRoute release/dawnwalker/dawnwalker@1.1 -qaOrientation landscape; snap bug090 update-landscape
  launch -qaRoute release/dawnwalker/dawnwalker@1.1 -qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5; snap bug090 update-landscape-ax5 ;;
headerart) # bug-076: Closed header art edge to edge, title 20 pt under it; game page and update page, portrait and landscape, std and AX5
  for g in dawnwalker minecraft; do
    launch -qaRoute gamepage/$g; sleep 6; snap headerart $g-page-portrait
    launch -qaRoute gamepage/$g -qaOrientation landscape; snap headerart $g-page-landscape
    launch -qaRoute gamepage/$g -UIPreferredContentSizeCategoryName $AX5; snap headerart $g-page-portrait-ax5
  done
  launch -qaRoute release/dawnwalker/dawnwalker@1.1; snap headerart update-portrait
  launch -qaRoute release/dawnwalker/dawnwalker@1.1 -qaOrientation landscape; snap headerart update-landscape
  launch -qaRoute release/dawnwalker/dawnwalker@1.1 -UIPreferredContentSizeCategoryName $AX5; snap headerart update-portrait-ax5
  launch -qaRoute release/dawnwalker/dawnwalker@1.1 -qaAppearance dark; snap headerart update-portrait-dark
  launch -qaRoute gamepage/dawnwalker -qaAppearance dark; snap headerart dawnwalker-page-portrait-dark
  launch -qaRoute gamepage/dawnwalker -qaAppearance dark -qaOrientation landscape; snap headerart dawnwalker-page-landscape-dark
  launch -qaRoute index-game/381234; sleep 6; snap headerart noart-portrait
  launch -qaRoute index-game/381234 -qaOrientation landscape; sleep 6; snap headerart noart-landscape
  launch -qaRoute gamepage/dawnwalker; fold 120 portrait; snap headerart tabletop-unchanged ;;
listplace) # polish-pose-change-scroll-anchor: the topmost update row survives Closed, Book, Open landscape, Tabletop, Closed (state line names the first rows)
  launch -qaRoute gamepage/dawnwalker
  sim-use swipe --from 233,560 --to 233,160 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2
  state closed; snap listplace 1-closed
  fold 90 landscape-left; sleep 3; state book; snap listplace 2-book
  fold 180 landscape-left; sleep 3; state open-landscape; snap listplace 3-open-landscape
  fold 120 portrait; sleep 3; state tabletop; snap listplace 4-tabletop
  fold 0 portrait; sleep 3; state closed-again; snap listplace 5-closed-again ;;
relaunch085) # bug-085: Minecraft 26.60 on a relaunch (every launch after the job's first carries saved state), Closed portrait and
  # landscape, std and AX5; 26.50; Dawnwalker as the control. The first launch only primes the state.
  launch -qaRoute release/dawnwalker/dawnwalker@1.1; sleep 6
  for size in std ax5; do
    [ $size = ax5 ] && S="-UIPreferredContentSizeCategoryName $AX5" || S=""
    for o in portrait landscape; do
      [ $o = landscape ] && O="-qaOrientation landscape" || O=""
      launch -qaRoute release/minecraft/minecraft@26.60 $S $O; sleep 10; state mc2660-$o-$size; snap relaunch085 mc2660-$o-$size
    done
  done
  launch -qaRoute release/minecraft/minecraft@26.50 -qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5; sleep 10; snap relaunch085 mc2650-landscape-ax5
  launch -qaRoute release/dawnwalker/dawnwalker@1.1 -qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5; sleep 6; snap relaunch085 dw-landscape-ax5 ;;
sweep085n1|sweep085n2|sweep085n3|sweep085l1|sweep085l2) # bug-085 sweep at AX5, every launch a relaunch (the job's first launch primes the
  # saved state). n1-n3: the newest PS5 update of each of the 73 games in latest.json, Closed portrait and landscape. l1-l2: the 10
  # longest bodies in latest.json in all six poses. One line per page: page (the update's title shows), e3 (Loading update or Can’t load updates, #718), gamepage (the game's page,
  # the "no longer available" fallback) or blank (neither: the bug-085 page).
  verdict() { local ui; ui=$(sim-use ui --device "$UDID" 2>/dev/null)
    if echo "$ui" | grep -q '#releaseTitle'; then echo page; elif echo "$ui" | grep -qE '#cantLoadUpdates|#missingUpdateLoading'; then echo e3; elif echo "$ui" | grep -qE '#addToLibrary|qa-page: |#rail\.more'; then echo gamepage; else echo blank; fi; }
  case $s in
    sweep085n1) L="lollipop-chainsaw-repop-208771|lollipop-chainsaw-repop-208771@1.22 car-dealer-simulator-248933|car-dealer-simulator-248933@major-2026-11-29 tamashika-329975|tamashika-329975@1.4.9 the-dark-pictures-anthology-little-hope-122120|the-dark-pictures-anthology-little-hope-122120@major-2022-09-30 sand-land-252480|sand-land-252480@1.0.5 one-piece-odyssey-194837|one-piece-odyssey-194837@post-2023-01-27 naruto-x-boruto-ultimate-ninja-storm-connections-239385|naruto-x-boruto-ultimate-ninja-storm-connections-239385@major-2026-08-20 my-singing-monsters-playground-150135|my-singing-monsters-playground-150135@major-2026-06-10 pickleball-328176|pickleball-328176@10.3.5 solvimus-370138|solvimus-370138@major-2026-11-28 phantom-blade-zero-250618|phantom-blade-zero-250618@1.0304629 daisenryaku-ssb2-368908|daisenryaku-ssb2-368908@2.0.5 hell-let-loose-vietnam-362063|hell-let-loose-vietnam-362063@2.0 crystal-project-181444|crystal-project-181444@1.7.1 minecraft|minecraft@26.60 where-winds-meet-214414|where-winds-meet-214414@2.4 void-breaker-339626|void-breaker-339626@1.0.11 unbeatable-144859|unbeatable-144859@2.6 taxi-chaos-2-364153|taxi-chaos-2-364153@1.1.1 reshine-399078|reshine-399078@hotfix-2026-11-27 planted-398336|planted-398336@1.0.9 motorcycle-mechanic-simulator-2021-142478|motorcycle-mechanic-simulator-2021-142478@major-2026-11-27 moonlighter-2-the-endless-vault-324570|moonlighter-2-the-endless-vault-324570@patch-2026-11-27 k-pop-rising-dream-to-shine-408838|k-pop-rising-dream-to-shine-408838@post-2026-11-27";;
    sweep085n2) L="jurassic-world-evolution-3-347650|jurassic-world-evolution-3-347650@1.6 far-away-train-150527|far-away-train-150527@major-2026-11-27 active-matter-322158|active-matter-322158@0.5.0.70 ace-combat-8-wings-of-theve-381247|ace-combat-8-wings-of-theve-381247@1.02.000 the-seven-deadly-sins-origin-194143|the-seven-deadly-sins-origin-194143@major-2026-11-27 solo-leveling-arise-overdrive-349302|solo-leveling-arise-overdrive-349302@patch-2026-11-27 ratatan-259339|ratatan-259339@1.2.4 infinity-nikki-228349|infinity-nikki-228349@post-2026-11-27 curse-of-resthaven-391801|curse-of-resthaven-391801@1.0.2423 ea-sports-fc-27-408819|ea-sports-fc-27-408819@1.3.0 hexologic-86323|hexologic-86323@major-2026-11-26 grime-ii-262671|grime-ii-262671@major-2026-11-26 grime-121295|grime-121295@major-2026-11-26 for-the-king-ii-217311|for-the-king-ii-217311@1.15.19 apex-legends|apex-legends@major-2026-11-26 crimson-desert-enhanced-125633|crimson-desert-enhanced-125633@2.06.00 company-of-heroes-3-156150|company-of-heroes-3-156150@3.0.4 arma-reforger-201789|arma-reforger-201789@1.9.0.42 anno-117-pax-romana-305246|anno-117-pax-romana-305246@patch-2026-11-26 taiko-no-tatsujin-rhythm-festival-191409|taiko-no-tatsujin-rhythm-festival-191409@major-2026-11-26 space-engineers-3239|space-engineers-3239@1.211.019 shadows-of-doubt-119273|shadows-of-doubt-119273@42.05 sacred-2-remaster-358752|sacred-2-remaster-358752@7.1 witcher-3|witcher-3@5.02";;
    sweep085n3) L="space-marine-2|space-marine-2@major-2026-11-26 lords-of-the-fallen-21593|lords-of-the-fallen-21593@2.5.338 valheim|valheim@1.0.31 fragpunk-305155|fragpunk-305155@major-2026-11-26 crystal-of-atlan-174674|crystal-of-atlan-174674@major-2026-11-26 chained-beasts-344588|chained-beasts-344588@major-2026-11-26 the-finals|the-finals@12.5.0 payday-3|payday-3@3.11.1 marvel-rivals|marvel-rivals@20261126 tokyo-xtreme-racer-314475|tokyo-xtreme-racer-314475@1.6.2 the-first-descendant-208476|the-first-descendant-208476@1.4.10 starward-301139|starward-301139@major-2026-11-26 ground-zero-hero-281603|ground-zero-hero-281603@patch-2026-11-26 speedrunners-2-king-of-speed-339614|speedrunners-2-king-of-speed-339614@1.9 planet-crafter-143574|planet-crafter-143574@2.203 mycopunk-342011|mycopunk-342011@2.0.6 kiln-386721|kiln-386721@3.0.2 derelikt-206842|derelikt-206842@3 dark-hours-251843|dark-hours-251843@1.0.29022 clive-barker-s-hellraiser-revival-356552|clive-barker-s-hellraiser-revival-356552@1.3 cairn-305017|cairn-305017@post-2026-11-25 anomalith-402530|anomalith-402530@post-2026-11-25 warhammer-survivors-376145|warhammer-survivors-376145@2.1.8 the-witch-s-bakery-278824|the-witch-s-bakery-278824@1.4.1 battlefield-6|battlefield-6@2.1.2.5";;
    sweep085l1) L="minecraft|minecraft@26.40 minecraft|minecraft@26.50 minecraft|minecraft@26.30 minecraft|minecraft@26.60 minecraft|minecraft@26.20";;
    sweep085l2) L="infinity-nikki-228349|infinity-nikki-228349@3.0 ratatan-259339|ratatan-259339@1.2.4 space-marine-2|space-marine-2@16.0 clive-barker-s-hellraiser-revival-356552|clive-barker-s-hellraiser-revival-356552@1.3 where-winds-meet-214414|where-winds-meet-214414@2.4";;
  esac
  launch -qaRoute release/dawnwalker/dawnwalker@1.1; sleep 4
  for gr in $L; do g=${gr%%|*}; r=${gr#*|}
    case $s in sweep085n*) P="closed closed-landscape";; *) P="closed closed-landscape book open open-portrait tabletop";; esac
    for p in $P; do
      case $p in closed-landscape) O="-qaOrientation landscape";; *) O="";; esac
      launch -qaRoute release/$g/$r -UIPreferredContentSizeCategoryName $AX5 $O; sleep 5
      case $p in book) fold 90 landscape-left;; open) fold 180 landscape-left;; open-portrait) fold 180 portrait;; tabletop) fold 120 portrait;; esac
      sleep 3; v=$(verdict); echo "sweep085 $s $p $r: $v"; [ $v = page ] || snap $s "$p-${r//[@.]/_}"
    done
  done ;;
readtime) # bug-083: Minecraft 26.60's read time says "in full" (625 items in closed sections). Closed portrait and Book, std and AX5
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    launch -qaRoute gamepage/minecraft; sleep 12   # the live feed carries 26.60, not the bundled fixtures
    xcrun simctl openurl "$UDID" "playscribe://release/minecraft/minecraft@26.60"; sleep 3
    sim-use tap --label "Open" --device "$UDID" >/dev/null 2>&1; sleep 4   # SpringBoard asks "Open in Playscribe?" first
    state closed-$tag; snap readtime 1-closed-portrait-$tag
    [ $tag = ax5 ] && { sim-use swipe --from 233,600 --to 233,250 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap readtime 1b-closed-portrait-$tag-scrolled; }
    fold 90 landscape-left; sleep 5; state book-$tag; snap readtime 2-book-$tag
    [ $tag = ax5 ] && { sim-use swipe --from 780,600 --to 780,250 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap readtime 2b-book-$tag-scrolled; }
  done
  xcrun simctl ui "$UDID" content_size large ;;
tilecap) # bug-134: Library tile captions in words (New update, Updated, Released, Expected, Watching). Closed std and AX5 (scrolled to the tiles) with 12 games, Date added in Closed, Book and Tabletop (Recently updated). The sort persists between launches, so each launch names it.
  for sz in L:UICTContentSizeCategoryL AX5:$AX5; do
    n=${sz%%:*}; c=${sz#*:}
    launch -qaRoute sort/updated -UIPreferredContentSizeCategoryName $c; sleep 2
    launch -qaRoute fill-library/12 -UIPreferredContentSizeCategoryName $c; sleep 3; sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap tilecap "1-closed-$n"
    sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap tilecap "1b-closed-$n-scrolled"
    sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap tilecap "1c-closed-$n-end"
  done
  launch -qaRoute sort/added; sleep 3; sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap tilecap "2-closed-added-L"
  launch -qaRoute sort/updated; fold 90 landscape-left; sleep 5; snap tilecap "3-book-L"
  launch -qaRoute sort/updated; fold 120 portrait; sleep 5; snap tilecap "4-tabletop-L" ;;
sortlist) # bug-277: Library Sort and Genre opened in every pose at the largest text, and in Book at standard text (a menu there). Book and Tabletop show a list in the page; prints each choice's frame.
  for ps in "book:90:landscape-left:$AX5" "tabletop:120:portrait:$AX5" "openl:180:landscape-left:$AX5" "openp:180:portrait:$AX5" "closed:0:portrait:$AX5" "closedl:0:landscape-left:$AX5" "bookstd:90:landscape-left:UICTContentSizeCategoryL"; do
    IFS=: read -r pn ang ori sz <<<"$ps"; SLTOP=20; [ "$pn" = tabletop ] && SLTOP=490
    for k in Sort Genre; do
      launch -qaRoute sort/updated -UIPreferredContentSizeCategoryName $sz; [ "$pn" = closed ] || fold $ang $ori; sleep 4
      sl_tap "#library${k}Menu" "$pn"; snap sortlist "$pn-$k"
      sim-use ui --device "$UDID" 2>/dev/null | grep -E '#library(Sort|Genre)(Item|Menu)' | cut -c1-150
    done
  done ;;
galleryground) # bug-288: Gallery's picture names on their ink ground in Closed, usual size and xxxLarge, light and dark, with Highland settlement chosen.
  launch -qaRoute gamepage/dawnwalker/gallery -qaAppearance light -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 6
  for q in 1 2 3 4 5; do sim-use swipe --from 6,540 --to 6,240 --duration 1.5 --device "$UDID" >/dev/null 2>&1; sleep 2
    f=$(sim-use ui --device "$UDID" 2>/dev/null | grep -F "Stone houses" | head -1 | grep -o '([0-9]*,[0-9]* [0-9]*x[0-9]*)' | tail -1 | tr '(),x' '    '); set -- $f
    if [ $# = 4 ] && [ $(($2+$4)) -lt 660 ]; then sim-use tap -x $(($1+$3/2)) -y $(($2+$4/2)) --device "$UDID" >/dev/null 2>&1; sleep 2; snap galleryground chosen; break; fi
    [ $q = 5 ] && { echo "galleryground: Highland settlement NOT FOUND"; FAILED="$FAILED galleryground:chosen"; }; done
  for v in "std:UICTContentSizeCategoryL" "xxxl:UICTContentSizeCategoryXXXL"; do IFS=: read -r n z <<<"$v"
    for a in light dark; do launch -qaRoute gamepage/dawnwalker/gallery -qaAppearance $a -UIPreferredContentSizeCategoryName $z; sleep 5
      for q in 1 2; do sim-use swipe --from 6,540 --to 6,240 --duration 1.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap galleryground "$n-$a-s$q"; done; done; done ;;
leadnames) # bug-287, bug-288: the News tab's lead above the fold in Tabletop (whole headline, or picture and name alone), then Gallery's picture names, with a long name chosen at the largest text.
  for v in "ax5:$AX5" "ax1:UICTContentSizeCategoryAccessibilityM" "std:UICTContentSizeCategoryL"; do IFS=: read -r n z <<<"$v"
    launch -qaRoute news -qaAppearance light -UIPreferredContentSizeCategoryName $z; sleep 5; fold 90 portrait || { echo "leadnames news-$n: FOLD FAILED"; FAILED="$FAILED leadnames:news-$n"; continue; }; sleep 8; snap leadnames "news-$n"; done
  launch -qaRoute gamepage/dawnwalker/gallery -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 6; snap leadnames gallery-closed-0
  for q in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do sim-use swipe --from 6,560 --to 6,200 --duration 1.5 --device "$UDID" >/dev/null 2>&1; sleep 2
    f=$(sim-use ui --device "$UDID" 2>/dev/null | grep -F "Stone houses" | head -1 | grep -o '([0-9]*,[0-9]* [0-9]*x[0-9]*)' | tail -1 | tr '(),x' '    '); set -- $f
    if [ $# = 4 ] && [ $(($2+$4)) -lt 660 ]; then snap leadnames gallery-closed-before; sim-use tap -x $(($1+$3/2)) -y $(($2+$4-20)) --device "$UDID" >/dev/null 2>&1; sleep 2; snap leadnames gallery-closed-chosen; break; fi
    [ $q = 14 ] && { echo "leadnames: Highland settlement NOT FOUND"; FAILED="$FAILED leadnames:chosen"; }; done
  for v in "ax3:UICTContentSizeCategoryAccessibilityXL" "xxxl:UICTContentSizeCategoryXXXL" "std:UICTContentSizeCategoryL"; do IFS=: read -r n z <<<"$v"
    launch -qaRoute gamepage/dawnwalker/gallery -qaAppearance light -UIPreferredContentSizeCategoryName $z; sleep 5
    for q in 1 2; do sim-use swipe --from 6,540 --to 6,240 --duration 1.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap leadnames "gallery-closed-$n-s$q"; done; done
  for v in closedl:0:landscape-left book:120:landscape-left openl:180:landscape-left openp:180:portrait; do IFS=: read -r n d o <<<"$v"
    launch -qaRoute gamepage/dawnwalker/gallery -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 5; fold "$d" "$o" || { echo "leadnames $n: FOLD FAILED"; FAILED="$FAILED leadnames:$n"; continue; }; sleep 6
    snap leadnames "gallery-$n"; sim-use swipe --from 6,400 --to 6,180 --duration 1.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap leadnames "gallery-$n-s1"; done ;;
sortgenre) # bug-282, bug-283: the Sort and Genre buttons with a genre chosen in all six poses at AX5, the Genre menu open where it is a system menu (its tick), and Book at usual size.
  for ps in "closed:0:portrait:$AX5" "closedl:0:landscape-left:$AX5" "book:90:landscape-left:$AX5" "tabletop:120:portrait:$AX5" "openl:180:landscape-left:$AX5" "openp:180:portrait:$AX5" "bookstd:90:landscape-left:UICTContentSizeCategoryL"; do
    IFS=: read -r pn ang ori sz <<<"$ps"; SLTOP=20; [ "$pn" = tabletop ] && SLTOP=490
    launch -qaRoute "genre/Role-playing+(RPG)/updated" -UIPreferredContentSizeCategoryName $sz; [ "$pn" = closed ] || fold $ang $ori; sleep 4
    # Brings the button on screen and opens it; the list in the page (Book, Tabletop) closes with a second tap, so its still has both buttons.
    sl_tap "#libraryGenreMenu" "$pn"; snap sortgenre "$pn-open"
    sim-use ui --device "$UDID" 2>/dev/null | grep -E '#library(Sort|Genre)(Item|Menu)|genres|Role-playing' | cut -c1-170
    if [ "$pn" = book ] || [ "$pn" = tabletop ]; then sl_tap "#libraryGenreMenu" "$pn"; else sim-use tap -x 6 -y 200 --device "$UDID" >/dev/null 2>&1; sleep 2; fi
    snap sortgenre "$pn-buttons"
  done ;;
genrepick) # bug-282: no genre chosen, open the Genre menu (tick on All genres), choose Adventure (in view at the top), open it again (tick on that), at AX5 in Closed.
  SLTOP=20; launch -qaRoute sort/updated -UIPreferredContentSizeCategoryName $AX5; sleep 4
  sl_tap "#libraryGenreMenu" first; snap genrepick "1-all"
  sl_tap "Adventure, " pick; snap genrepick "2-chosen"
  sl_tap "#libraryGenreMenu" again; snap genrepick "3-again"
  sim-use ui --device "$UDID" 2>/dev/null | grep -E 'genres|games|1 game|libraryGenreMenu' | cut -c1-170 ;;
tilelines|tilelines-*) # bug-315: every line a Library tile can show, at the largest text, AX3 and AX2 in Closed upright (two, two and three tiles to a row), then at the largest text in Book; and the real Library and Upcoming at the largest text. tilelines-<ax5|ax3|ax2|std|demo|upcoming|book> shoots one part.
  part=${s#tilelines}; part=${part#-}
  # The finger starts in the 16 pt left margin: on the Sorted by button the swipe is the button's, and 13 AX3 stills all showed the top (run 53208371231).
  tl() { local n=$1 c=$2 k a b; for k in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do [ $k -gt $c ] && break; snap tilelines "$n-$k"; sim-use swipe --from 8,600 --to 8,270 --duration 1.2 --device "$UDID" >/dev/null 2>&1; sleep 2; done
    a=$(grep -hE '#libraryTab-playing|#tile-' "$OUT"/*-tilelines-"$n"-1-*ui.txt | cut -c1-200 | head -3); b=$(grep -hE '#libraryTab-playing|#tile-' "$OUT"/*-tilelines-"$n"-2-*ui.txt | cut -c1-200 | head -3)
    [ "$a" = "$b" ] && { echo "FAIL tilelines $n: the page did not scroll"; FAILED="$FAILED tilelines-$n"; }; return 0; }
  for v in "ax5 $AX5 16" "ax3 UICTContentSizeCategoryAccessibilityXL 15" "ax2 UICTContentSizeCategoryAccessibilityL 7" "std UICTContentSizeCategoryL 5"; do read -r n sz c <<<"$v"
    [ -n "$part" ] && [ "$part" != "$n" ] && continue
    launch -qaRoute tile-lines -UIPreferredContentSizeCategoryName "$sz"; sleep 5; tl "closed-$n" $c; done
  if [ -z "$part" ] || [ "$part" = demo ]; then launch -qaRoute sort/updated -UIPreferredContentSizeCategoryName $AX5; sleep 5; tl closed-ax5-demo 5; fi
  if [ -z "$part" ] || [ "$part" = upcoming ]; then launch -qaRoute library/upcoming-seeded -UIPreferredContentSizeCategoryName $AX5; sleep 5; tl closed-ax5-upcoming 2; fi
  if [ -z "$part" ] || [ "$part" = book ]; then launch -qaRoute tile-lines -UIPreferredContentSizeCategoryName $AX5; sleep 5; fold 120 landscape-left; sleep 6; tl book-ax5 5; fold 0 portrait; fi ;;
topedge311) # bug-311: Closed upright, scrolled a little at a time: no strip crosses the covers or text near the top edge (y 13 to 24), light and dark.
  for v in library/playing:lib library/upcoming-seeded:upcoming many-updates/updates:updates library/playing:news gamepage/dawnwalker:game; do r=${v%%:*}; n=${v##*:}
    for ap in light dark; do [ "$ap" = dark ] && case $n in (updates|news) continue;; esac
      launch -qaRoute "$r" -qaAppearance "$ap"; sleep 5
      [ "$n" = news ] && { sim-use tap --label News --device "$UDID" >/dev/null 2>&1; sleep 4; }
      snap topedge311 "$n-$ap-0"
      if [ "$n" = lib ]; then hd=$(did)   # the front cover settles whole or gone once let go, so its part-scrolled state is filmed with the finger still down (stills landed after the swipe, run 53126155545)
        xcrun simctl io "$UDID" recordVideo --display=$hd --force "$OUT/$SHA-topedge311-$n-$ap-held.mov" >/dev/null 2>&1 & hp=$!; sleep 3
        sim-use swipe --from 200,640 --to 200,180 --duration 10 --device "$UDID" >/dev/null 2>&1; sleep 2; kill -INT $hp; wait $hp 2>/dev/null; fi
      for k in 1 2 3 4; do sim-use swipe --from 200,620 --to 200,400 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 2; snap topedge311 "$n-$ap-$k"; done; done; done ;;
sectionmenu) # bug-282: the game page's section menu open at AX5 in Closed: one tick, on the section in use, with What's new and then Companion in use.
  SLTOP=20; launch -qaRoute gamepage/dawnwalker -UIPreferredContentSizeCategoryName $AX5; sl_tap "section picker" sections; snap sectionmenu "1-whatsnew"
  sl_tap '"Companion"' pick; sleep 2; sl_tap "section picker" again; snap sectionmenu "2-companion"
  sim-use ui --device "$UDID" 2>/dev/null | grep -E ' Button ' | cut -c1-150 ;;
libplace) # bug-075 ac_scroll: the Library keeps the card at the top through Closed, Book, Open landscape, Tabletop, Closed
  # AX5: the page is tall enough to scroll past the first cards and tiles (at standard size the fixture's page ends before any mark is above the top)
  launch -qaRoute plus-demo -UIPreferredContentSizeCategoryName $AX5
  for n in 1 2; do sim-use swipe --from 233,640 --to 233,140 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1; done; sleep 2
  state closed; snap libplace 1-closed
  fold 90 landscape-left; sleep 3; state book; snap libplace 2-book
  fold 180 landscape-left; sleep 3; state open-landscape; snap libplace 3-open-landscape
  fold 120 portrait; sleep 3; state tabletop; snap libplace 4-tabletop
  fold 0 portrait; sleep 3; state closed-again; snap libplace 5-closed-again
  # Theo's review of #696: Back from a game in the same pose lands on the same tile, not the card top (no restore without a pose change)
  launch -qaRoute plus-demo
  sim-use swipe --from 233,560 --to 233,300 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2
  state before-open; snap libplace 6-before-open
  f=$(sim-use ui --device "$UDID" 2>/dev/null | grep 'The Blood of Dawnwalker, last' | head -1 | grep -o '([0-9.,]* [0-9.x]*)' | tr -d '()')
  if [ -n "$f" ]; then x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; snap libplace 7-game-opened
    sim-use tap --label "Back to Library" --device "$UDID" >/dev/null 2>&1; sleep 3
  else echo "no Dawnwalker tile on screen after the scroll"; fi
  state after-back; snap libplace 8-after-back ;;
tourlook|tourlook-film|tourlook-title|tourlook-light|tourlook-dark|tourlook-ax5|tourlook-empty|tourlook-taps) # s-082 tour highlight: the faded page, its lit part and the line to the notes, steps 1 and 2 in six poses (all light; -dark Closed and Open; -ax5; -empty: Open a game)
  tl_id() { sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()' | sed 's/[, x]/ /g' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}'; }
  tl_wait() { local k a; for k in 1 2 3 4 5 6 7 8; do a=$(tl_id "$1"); [ -n "$a" ] && { echo "$a"; return 0; }; sleep 3; done; }   # the list can read empty for a while after a fold or a push
  tl_pose() { # name route fold-args...: step 1, Next, step 2
    local n=$1 r=$2 at k; shift 2
    launch -qaRoute "$r" $TLARGS
    # A fold the simulator can't make costs its own pose, not the poses after it (run 53252175073 stopped at Tabletop).
    [ $# -gt 0 ] && { ( fold "$@" ) || { FAILED="$FAILED tourlook-$n-fold"; return 0; }; LASTFOLD="$1 ${2:-portrait}"; mark; }
    sleep 5; snap tourlook "$n-1"
    # After a fold sim-use can read the old 466x678 scene for a while (run 53244870760: Next on the still, not in the tree).
    for k in 1 2 3 4 5 6 7 8; do at=$(tl_id tourNext); [ -n "$at" ] && break; sleep 3; done
    [ -n "$at" ] || { echo "FAIL tourlook $n: no Next on step 1"; FAILED="$FAILED tourlook-$n"; return 0; }
    sim-use tap -x "${at% *}" -y "${at#* }" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourlook "$n-2"
    sim-use ui --device "$UDID" 2>/dev/null | grep -q '#tourDone' || { echo "FAIL tourlook $n: step 2 did not follow Next"; FAILED="$FAILED tourlook-$n"; }; }
  want=${s#tourlook}; want=${want#-}
  launch -qaRoute tour/first; sleep 10   # the route takes the newest update the phone holds: let the feed's arrive first
  case "$want" in ""|film) # Iris's sign: the line being drawn, then Next and Done, with Reduce Motion off and on; Increase Contrast in light
    for m in NO YES; do launch -qaRoute tour/first -qaAppearance light -qaReduceMotion $m; fold 90 landscape-left; sleep 4
      xcrun simctl io "$UDID" recordVideo --display=3 --force "$OUT/$SHA-tourlook-film-reducemotion-$m.mov" >/dev/null 2>&1 & fp=$!; sleep 3
      fold 180 landscape-left; sleep 4
      for id in tourNext tourDone; do at=$(tl_wait $id); [ -n "$at" ] || { echo "FAIL tourlook film $m: no $id"; FAILED="$FAILED tourlook-film-$id"; continue; }
        sim-use tap -x "${at% *}" -y "${at#* }" --device "$UDID" >/dev/null 2>&1; sleep 4; done
      kill -INT $fp 2>/dev/null; wait $fp 2>/dev/null; done
    xcrun simctl ui "$UDID" increase_contrast enabled; TLARGS="-qaAppearance light"; tl_pose contrast-open tour/first 180 landscape-left
    xcrun simctl ui "$UDID" increase_contrast disabled ;; esac
  case "$want" in ""|title) TLARGS="-qaAppearance light"
    # The same tab with no tour, opened in Open upright: has it its title?
    launch -qaRoute two-update $TLARGS; fold 180 portrait; sleep 4; sim-use tap --label Updates --device "$UDID" >/dev/null 2>&1; sleep 3; snap tourlook std-open-upright-plain-updates
    launch -qaRoute two-update/updates $TLARGS; fold 180 portrait; sleep 4; snap tourlook std-open-upright-plain-unfolded   # seen in Closed first
    for t in News Search; do sim-use tap --label $t --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourlook "std-open-upright-plain-$t"; done   # the other two tabs with a title (bug-351)
    tl_pose std-open-upright tour/first 180 portrait ;; esac
  case "$want" in ""|light) TLARGS="-qaAppearance light"
    tl_pose std-book tour/first 90 landscape-left
    TLARGS="-qaAppearance light -pageOnLeft YES" tl_pose std-book-swapped tour/first 90 landscape-left
    tl_pose std-open tour/first 180 landscape-left
    tl_pose std-tabletop tour/first 120 portrait
    tl_pose std-closed tour/first
    tl_pose std-closed-sideways tour/first 0 landscape-left
    # Folded while step 1 shows: the lit parts and the line are drawn again for the new pose.
    launch -qaRoute tour/first $TLARGS; sleep 4; fold 90 landscape-left; sleep 5; snap tourlook std-fold-closed-book-1 ;; esac
  case "$want" in ""|dark) TLARGS="-qaAppearance dark"
    tl_pose dark-open tour/first 180 landscape-left
    tl_pose dark-closed tour/first ;; esac
  case "$want" in ""|ax5) TLARGS="-qaAppearance light -UIPreferredContentSizeCategoryName $AX5"
    tl_pose ax5-book tour/first 90 landscape-left
    tl_pose ax5-tabletop tour/first 120 portrait
    tl_pose ax5-closed tour/first ;; esac
  case "$want" in ""|empty) for z in std ax5; do TLARGS="-qaAppearance light"; [ $z = ax5 ] && TLARGS="$TLARGS -UIPreferredContentSizeCategoryName $AX5"
    tl_pose $z-empty-closed tour/1/empty
    tl_pose $z-empty-tabletop tour/1/empty 120 portrait; done ;; esac
  # Quinn on #1244: nothing behind the fade takes a tap, the lit game does; and a dark page with no notes (Roblox) keeps a light clock.
  case "$want" in ""|taps) TLARGS="-qaAppearance light"
    tl_tree() { sim-use ui --device "$UDID" 2>/dev/null | grep -E '^ *@[0-9]+' | grep -vE '#(qa|poseProbe|foldAudit|tourTabBar)|:[0-9][0-9]' | sed 's/^ *@[0-9]* *\(#[0-9]* \)*//'; }
    tl_tap() { # what x y same|opens
      local b a; b=$(tl_tree); sim-use tap -x "$2" -y "$3" --device "$UDID" >/dev/null 2>&1; sleep 2; a=$(tl_tree)
      echo "tourlook tap: $1 at $2,$3; then on screen:"; echo "$a" | sed 's/^/    /'
      if [ "$a" = "$b" ]; then echo "tourlook tap: $1: nothing changed"; [ "$4" = same ] || { echo "FAIL tourlook taps: $1 did nothing"; FAILED="$FAILED tourlook-tap-$1"; }
      else echo "tourlook tap: $1: changed"; [ "$4" = opens ] || { echo "FAIL tourlook taps: $1 was taken"; FAILED="$FAILED tourlook-tap-$1"; }; fi; }
    launch -qaRoute tour/first $TLARGS; sleep 5
    tl_tap share 340 277 same; tl_tap updates-tab 417 523 same; tl_tap back 43 48 same; snap tourlook std-taps-step1
    launch -qaRoute tour/1/empty $TLARGS; sleep 5
    tl_tap settings 417 198 same; tl_tap faded-cover 170 420 same; tl_tap faded-plus 198 478 same
    tl_tap lit-game 93 478 opens; sleep 2; snap tourlook std-taps-opened   # where its + was
    # The list can read empty for a while after a page opens (run 53295024129), so each step waits for its button, and a miss prints the list.
    for id in tourNext tourDone; do at=$(tl_wait $id)
      if [ -n "$at" ]; then sim-use tap -x "${at% *}" -y "${at#* }" --device "$UDID" >/dev/null 2>&1; else echo "tourlook tap: no $id"; tl_tree; fi; sleep 4; done
    at=$(tl_wait outerNoticeNotNow); [ -n "$at" ] && { sim-use tap -x "${at% *}" -y "${at#* }" --device "$UDID" >/dev/null 2>&1; sleep 3; }   # the tour's last notice covers the Library
    a=""; for k in 1 2 3 4 5; do a=$(tl_tree); echo "$a" | grep -q 'Add your first game' && break; sleep 3; done
    snap tourlook std-taps-library
    if echo "$a" | grep -q 'Add your first game'; then echo "tourlook tap: the Library is still empty"
    else echo "FAIL tourlook taps: no empty Library; on screen:"; echo "$a"; FAILED="$FAILED tourlook-tap-library"; fi
    launch -qaRoute tour/page/17269 $TLARGS; sleep 6; snap tourlook std-dark-no-notes-closed ;; esac ;;
tourplace) # bug-081: tour steps 1 and 2 (the words, the card whole, no ring at AX3 and above) in every pose, standard and AX5 (#703: no spoiler step).
  tourpose() { # name fold-args... ; extra launch args come from $TOURARGS
    local name=$1; shift
    launch -qaRoute tour/1 $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    snap tour "$name-step1"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 3
    snap tour "$name-step2"
    echo "tour $name card buttons on screen: $(sim-use ui --device "$UDID" 2>/dev/null | grep -cE 'Button +"(Next|Done|Skip|Skip tour)"')"; }
  for size in std ax5; do
    if [ $size = ax5 ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; else TOURARGS=""; fi
    tourpose "$size-closed-portrait"
    TOURARGS="$TOURARGS -qaOrientation landscape" tourpose "$size-closed-landscape"
    tourpose "$size-book" 90 landscape-left
    tourpose "$size-open-landscape" 180 landscape-left
    tourpose "$size-tabletop" 120 portrait
    tourpose "$size-open-portrait" 180 portrait
  done ;;
alertland) # bug-146: the N-7 pill (in the tree, tile already marked) and the page its tap lands on (game-name heading, "‹ Game" Back) in
  # Closed and Tabletop at std and AX5, Open portrait at std; then a real push in Closed, shot about every second for 12 s (8 s pill), the pill
  # tapped and the update read, and Notification Centre pulled down (the read alert is gone from it).
  ptap() { sim-use tap "#newOnPS5Pill" --wait-timeout 5 --device "$UDID" >/dev/null 2>&1 && echo "alertland: pill tapped" || echo "alertland: pill not tapped"; sleep 3; }
  for sz in std AX5; do size=UICTContentSizeCategoryL; [ $sz = AX5 ] && size=$AX5
    launch -qaRoute pill -UIPreferredContentSizeCategoryName $size; snap alertland "$sz-1-closed-pill"
    ptap; snap alertland "$sz-2-closed-landing"
    launch -qaRoute pill -UIPreferredContentSizeCategoryName $size; fold 90 portrait; sleep 3; snap alertland "$sz-3-tabletop-pill"
    ptap; snap alertland "$sz-4-tabletop-landing"
  done
  launch -qaRoute pill; fold 180 portrait; sleep 3; snap alertland "std-5-openportrait-pill"
  ptap; snap alertland "std-6-openportrait-landing"
  launch; sleep 2; pd=$(did)
  xcrun simctl push "$UDID" $B "$(dirname "$0")/release.apns" >/dev/null 2>&1 &
  t0=$(date +%s.%N)
  for k in $(seq -w 0 11); do xcrun simctl io "$UDID" screenshot --display=$pd "$OUT/$SHA-alertland-push-t$k-inner-shot.png" >/dev/null 2>&1
    echo "alertland push still $k at $(python3 -c "print(round($(date +%s.%N)-$t0,1))") s"; sleep 0.6; done
  wait
  # Notification Centre opens on the lock-screen view; its history is one swipe up from the middle.
  nc() { sim-use swipe --from 233,2 --to 233,560 --duration 0.4 --device "$UDID" >/dev/null 2>&1; sleep 2
    sim-use swipe --from 233,520 --to 233,260 --duration 0.4 --device "$UDID" >/dev/null 2>&1; sleep 2; snap alertland "$1"
    sim-use swipe --from 233,676 --to 233,300 --duration 0.3 --device "$UDID" >/dev/null 2>&1; sleep 2; }
  waitpill() { local i; for i in $(seq 1 12); do sim-use ui --device "$UDID" 2>/dev/null | grep -q '#newOnPS5Pill' && { echo "alertland: pill up after try $i"; sleep 1; return 0; }; sleep 1; done; echo "alertland: pill never showed"; return 1; }
  # Control: an alert that arrives with the app open is listed in Notification Centre (N-7, .list) until its update is opened.
  launch; sleep 2; xcrun simctl push "$UDID" $B "$(dirname "$0")/release.apns" >/dev/null 2>&1; sleep 10; nc "push-3-notification-centre-control"
  # The bug: open it through the pill, then Notification Centre no longer lists it.
  launch; sleep 2; xcrun simctl push "$UDID" $B "$(dirname "$0")/release.apns" >/dev/null 2>&1 &
  waitpill && ptap; wait; snap alertland "push-4-landing"
  nc "push-5-notification-centre-after" ;;
selfadd) # bug-148: the "Add … yourself" form, its "Did you mean" alert (a release-day game from the live feed), then "Add as typed": the tile
  # and the page. Closed at std and AX5, Tabletop at std. SELFADD_NAME (default "dome keeper", released 14 Dec, in the feed's release-day list to 17 Dec).
  nm=$(echo "${SELFADD_NAME:-dome keeper}" | tr ' ' '+')
  tapline() { local l; l=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1); echo "selfadd tap: $l"
    local x y w h; read -r x y w h <<<"$(echo "$l" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  ')"
    [ -n "${x:-}" ] && sim-use tap -x "$(python3 -c "print(int($x+$w/2))")" -y "$(python3 -c "print(int($y+$h/2))")" --device "$UDID" >/dev/null 2>&1; sleep 3; }
  for v in std:UICTContentSizeCategoryL:closed AX5:$AX5:closed std:UICTContentSizeCategoryL:tabletop; do
    sz=${v%%:*}; rest=${v#*:}; c=${rest%:*}; pose=${rest##*:}; n="$sz-$pose"
    launch -qaRoute "add/custom/$nm" -UIPreferredContentSizeCategoryName $c
    # Tabletop: after the fold sim-use can still see the old 466x678 scene, and every tap misses (01519b1); wait until it reads the new one.
    [ $pose = tabletop ] && { fold 90 portrait; for k in $(seq 1 15); do sim-use ui --device "$UDID" 2>/dev/null | grep -q 'is smaller than the' || break; sleep 2; done; }
    sleep 4; snap selfadd "$n-1-form"
    # AX5 Closed: the Add button is below the first screen and not built until scrolled to.
    sim-use ui --device "$UDID" 2>/dev/null | grep -q '#addCustomSave' || { sim-use swipe --from 200,520 --to 200,160 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; }
    tapline '#addCustomSave'; snap selfadd "$n-2-did-you-mean"
    # The match step is now a section of the form (not an alert): at AX5 its last button can sit below the first screen.
    # Tabletop: the sheet is in the lower half, so the swipe starts low on the sheet (f9d0acd: a swipe from y 520 moved nothing).
    if [ $pose = tabletop ]; then sw="300,900 300,620"; else sw="200,520 200,160"; fi
    for k in 1 2 3; do sim-use ui --device "$UDID" 2>/dev/null | grep -q '#addAsTyped' && break
      sim-use swipe --from ${sw% *} --to ${sw#* } --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap selfadd "$n-2b-did-you-mean-scrolled-$k"; done
    tapline '#addAsTyped'; sleep 2; snap selfadd "$n-3-library"
    # Closed: swipe on the cover, not the pinned alerts offer at the bottom, until the new tile is on screen.
    [ $pose = closed ] && { for k in 1 2 3 4 5; do sim-use ui --device "$UDID" 2>/dev/null | grep -q '#tile-custom-' && break
      sim-use swipe --from 200,300 --to 200,60 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; done; snap selfadd "$n-4-tile"; }
    tapline '#tile-custom-'; sleep 2
    # A tile tap can land while the Library is still settling (f9d0acd std): tap once more if the page is not up.
    sim-use ui --device "$UDID" 2>/dev/null | grep -q '"Added by you"' || { tapline '#tile-custom-'; sleep 2; }
    snap selfadd "$n-5-page"
  done ;;
comeback) # s-09-comeback-page: Dawnwalker's comeback page (bug break: fixes first, reason line) in Closed, Book and Tabletop, std and AX5,
  # top and scrolled to the end (Jump back in, link row, Still on a break). Also the finished eyebrow in Closed std.
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    fold 0 landscape-left; sleep 2; fold 0 portrait; sleep 2
    launch -qaRoute comeback/dawnwalker/bug; sleep 4; snap comeback 1-closed-$tag
    scroll_end 233,560 233,160 comeback-$tag; snap comeback 2-closed-end-$tag
    launch -qaRoute comeback/dawnwalker/bug; fold 90 landscape-left; sleep 4; snap comeback 3-book-$tag
    scroll_end 700,560 700,160 comeback-book-$tag; snap comeback 4-book-end-$tag
    launch -qaRoute comeback/dawnwalker/bug; fold 90 landscape-left; sleep 3; fold 90 portrait
    for k in $(seq 1 15); do sim-use ui --device "$UDID" 2>/dev/null | grep -q 'is smaller than the' || break; sleep 2; done
    sleep 2; snap comeback 5-tabletop-$tag
    scroll_end 300,800 300,560 comeback-tt-$tag; snap comeback 6-tabletop-end-$tag  # starts above the pinned Jump back in bar (std), on the scroll
  done
  xcrun simctl ui "$UDID" content_size large; fold 0 portrait
  launch -qaRoute comeback/dawnwalker/finished; sleep 4; snap comeback 7-closed-finished-std ;;
comeback173) # bug-173 (Jun, Leah; Iris): the comeback page makes the case to return: What this update brings under the stage, the Gallery
  # from the game page's media, See what's new (opens the newest update, status unchanged), I'm playing again with Undo, Remind me.
  # Closed std + AX5, Book std (no empty half), Tabletop std, a break back-dated 3 months, and an Update with fixes stand-in.
  words() { sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "brings|see what|playing again|marked as playing|undo|remind me|gallery|no fixes|back to|pose:" | head -12 | sed "s/^/comeback173 $1: /"; }
  fold 0 portrait; sleep 2
  launch -qaRoute comeback/dawnwalker/bug/major -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 5; snap comeback173 1-closed-std; words closed-std
  scroll_end 233,560 233,160 comeback173-std; snap comeback173 2-closed-end-std; words closed-end-std
  sim-use tap "#comebackPlayingAgain" --wait-timeout 6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap comeback173 3-closed-playing-again-std; words closed-after-tap
  launch -qaRoute comeback/dawnwalker/bug/major -UIPreferredContentSizeCategoryName $AX5; sleep 5; snap comeback173 4-closed-AX5; words closed-AX5
  launch -qaRoute comeback/dawnwalker/waiting/3months -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 5; snap comeback173 5-closed-3months-std; words closed-3months
  launch -qaRoute comeback/dawnwalker/bug/mixed -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; fold 90 landscape-left; sleep 5; snap comeback173 6-book-mixed-std; words book-std
  launch -qaRoute comeback/dawnwalker/bug/major -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; fold 90 landscape-left; sleep 3; fold 90 portrait
  for k in $(seq 1 15); do sim-use ui --device "$UDID" 2>/dev/null | grep -q 'is smaller than the' || break; sleep 2; done
  sleep 2; snap comeback173 7-tabletop-std; words tabletop-std
  fold 0 portrait; sleep 2
  launch -qaRoute comeback/dawnwalker/bug/major -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 5
  sim-use tap "#comebackSeeWhatsNew" --wait-timeout 6 --device "$UDID" >/dev/null 2>&1; sleep 3; snap comeback173 8-closed-see-whats-new-std
  sim-use ui --device "$UDID" 2>/dev/null | grep -i -E "simulated|taking a break|playing now" | head -6 | sed "s/^/comeback173 after-see-whats-new: /" ;;
video) # row 9: hinge sweep recording with frame timing
  launch -qaRoute library/playing; fold 180 landscape-left
  sim-use record-video --device "$UDID" --fps 60 --output "$OUT/$SHA-video-sweep.mp4" >/dev/null 2>&1 & rp=$!
  sleep 3; for a in 180 170 160 150 140 130 120 110 100 90 80 70 60 70 80 90 100 110 120 130 140 150 160 170 180; do sim-use ios fold $a --device "$UDID" >/dev/null 2>&1; sleep 1.5; done
  sleep 2; kill -INT $rp 2>/dev/null; wait $rp 2>/dev/null
  if command -v ffprobe >/dev/null; then ffprobe -v error -select_streams v -show_entries frame=pts_time -of csv=p=0 "$OUT/$SHA-video-sweep.mp4" \
    | python3 -c 'import sys;t=[float(x) for x in sys.stdin if x.strip()];g=[(b-a)*1000 for a,b in zip(t,t[1:])];print("frames",len(t),"(frames are emitted only when the screen changes: gaps are NOT hitches; row 9 needs the app frame log) max gap ms",round(max(g),1) if g else 0,"gaps>100ms",sum(x>100 for x in g))' | tee "$OUT/$SHA-video-frame-gaps.txt"; fi ;;
  *) # qa-shoot-wrong-ref-fails-closed: a scenario this ref does not have used to match nothing and the run still passed, with no output.
    echo "FAIL unknown scenario '$s' on this ref: nothing was shot (dispatch from, or with the scripts of, the branch that has it)"; FAILED="$FAILED unknown:$s" ;;
esac; LOOP_OK=1; done
[ "$LOOP_OK" = 1 ] || { echo "FAILED: scenario '$s' stopped on a shell error (see the line above); later steps and scenarios never ran, so the stills are incomplete"; exit 1; }
echo "scenarios took $(( $(date +%s) - T0 )) s"
[ -z "$CUT" ] || { echo "CUT FOR TIME, not shot:$CUT (dispatch these on their own; tour poses run one per name, e.g. tourgate-std-tabletop)"; FAILED="$FAILED cut:$(echo $CUT | tr ' ' ,)"; }
[ -z "${FAILED:-}" ] || { echo "FAILED:$FAILED"; exit 1; }
