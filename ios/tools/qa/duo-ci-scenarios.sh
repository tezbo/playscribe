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
# #1183: the "qa-layout-loop:" lines are NSLog (no subsystem), so the applog stream drops them; read them back from the device log.
ll() { echo "$1: qa-layout-loop lines:"; xcrun simctl spawn "$UDID" log show --last 3m --style compact --predicate 'eventMessage CONTAINS "qa-layout-loop"' 2>/dev/null | grep 'qa-layout-loop:' | tail -12 | cut -c1-420 | sed "s/^/  /"; echo "$1: end"; }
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
libcap) # Quinn: Library tile captions, Closed portrait AX5, tiles in frame. Launch library/playing, swipe up a step at a time (outline read each time, no still) until a #tile- is listed on screen, then a still; two more steps with stills.
  launch -qaRoute library/playing -qaOrientation portrait -UIPreferredContentSizeCategoryName $AX5; sleep 4
  for k in 1 2 3 4 5 6 7 8; do sim-use swipe --from 233,560 --to 233,220 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2
    ui=$(sim-use ui --device "$UDID" 2>/dev/null); tl=$(echo "$ui" | grep -c '#tile-'); echo "libcap swipe $k: tiles listed $tl"
    if [ "$tl" -gt 0 ]; then snap libcap "tiles-$k"; echo "$ui" | grep -E 'tile-|Likely|Updated|New update|PS5' | cut -c1-140 | head -12 | sed 's/^/libcap words: /'; sim-use swipe --from 233,560 --to 233,300 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap libcap "tiles-$k-more"; break; fi; done ;;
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
      tapId replayTour && sim-use ui --device "$UDID" 2>/dev/null | grep -qE "Tour, step|tourWelcome" && break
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
    # s-tour-b-01: Replay tour (and the welcome's Take the tour) opens on the pick-games screen; Skip for now leads on to step 1 (the picker
    # itself is the -pick step below). Run 51797220258 (ax5 Tabletop): the old walk waited for a welcome that Replay never shows, so
    # steps 1 to Done were all stills of the picker.
    if sim-use ui --device "$UDID" 2>/dev/null | grep -q "tourPickSkip"; then
      sim-use tap --label "Skip for now" --device "$UDID" >/dev/null 2>&1; sleep 4
    else echo "FAIL tourgate $name: the pick-games screen was not on screen after Replay"; FAILED="$FAILED tourgate-$name-pick-first"; fi
    sleep 3; snap tourgate "$name-1"
    drag7 "$name-1drag"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate "$name-2"
    drag7 "$name-2drag"
    sim-use tap --label "Done" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate "$name-3-done"; }
  skipgate() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }; settled "$name" settings "$@" || return 0
    for i in $(seq 1 24); do
      tapId replayTour && sim-use ui --device "$UDID" 2>/dev/null | grep -qE "Tour, step|tourWelcome" && break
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
      for sw in 1 2 3 4 5 6 7 8 9 10; do
        sim-use swipe --from "200,380" --to "200,150" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2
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
    SCROLLREQ="tourAlertsTurnOn tourAlertsNotNow" stepgate "$name-first" tour/first "tourTipGotIt tourSkipTour" "$@"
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
offertab) # Iris pass bar (N-1, bug-135) for the alerts offer at Tabletop AX5: add-game-offer/dawnwalker, fold 90 portrait, then ONE short swipe at a time (150 pt) up to 8 times, a still and the Alerts/Turn on alerts/Not now lines of the outline after each, so the offer shows between the first row of tiles and the chips if it is there. Pass bar: (1) offer right after the first row of tiles, before the chips; (2) title wraps whole; (3) Turn on alerts and Not now stacked, primary first, each 44 pt or more; (4) nothing tappable above the fold.
  launch -qaRoute add-game-offer/dawnwalker -UIPreferredContentSizeCategoryName $AX5; fold 90 portrait; sleep 6
  for k in 1 2 3 4 5 6 7 8 9; do sim-use ui --device "$UDID" 2>/dev/null | grep -q 'is smaller than the' || break; sleep 2; done
  snap offertab "0-first"; echo "offertab 0 words: $(sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'alerts|Not now|tabletopSearch|tile-' | cut -c1-120 | head -8 | tr '\n' '|')"
  for k in 1 2 3 4 5 6 7 8; do
    sim-use swipe --from 300,900 --to 300,750 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap offertab "$k-swipe"
    echo "offertab $k words: $(sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'alerts|Not now|tabletopSearch|tile-' | cut -c1-120 | head -8 | tr '\n' '|')"
  done ;;
foldtype|foldtype-a|foldtype-b) # Sam 26 Dec (search focus hold): fold and unfold WHILE TYPING in the Add sheet, std size. Variant A (tester path): route add/type (Type it, no autofocus), TAP the field, so the keyboard comes up by a real tap and the app sets addKeyboardWanted. Variant B: route add/picked/elden+ring (typed text "elden ring", one pick, keyboard wanted). Each variant: 3 rounds of fold 120 landscape-left (Book), unfold to Closed (fold 0), then Open portrait (fold 180) and back to Closed. After EACH pose wait 12 s then read the outline: the "addstate pose= kb= picked= q=" label (kb>0 = keyboard height, q = typed characters) and keyboard rows. Pass bar: every Book/Open/Closed read says KEYBOARD UP with kb>0; variant B keeps q=10. Tabletop is NOT folded to: by design (#973) the keyboard goes down there and does not return.
  fk() { local ui; ui=$(sim-use ui --device "$UDID" 2>/dev/null)
    local st kb; st=$(echo "$ui" | grep -o 'addstate [^"]*' | head -1); kb=$(echo "$st" | grep -o 'kb=[0-9]*' | head -1 | cut -d= -f2)
    local up=DOWN
    if [ -n "$kb" ]; then [ "$kb" -gt 0 ] && up=UP; else echo "$ui" | grep -qi 'keyboard' && up=UP; fi
    echo "foldtype $1: KEYBOARD $up | $st | $(echo "$ui" | grep -o 'pose: [a-z]*[^"]*' | head -1) | keyboard rows: $(echo "$ui" | grep -ci keyboard)"
    [ "$up" = UP ] || FAILED="$FAILED foldtype-down:$1"; }
  ftloop() { local v=$1
    for r in 1 2 3; do
      fold 120 landscape-left; sleep 12; snap foldtype "$v-r$r-book"; fk "$v-r$r-book"
      fold 0 portrait; sleep 12; snap foldtype "$v-r$r-closed-after-book"; fk "$v-r$r-closed-after-book"
      fold 180 portrait; sleep 12; snap foldtype "$v-r$r-open"; fk "$v-r$r-open"
      fold 0 portrait; sleep 12; snap foldtype "$v-r$r-closed-after-open"; fk "$v-r$r-closed-after-open"
    done; }
  case "$s" in foldtype|foldtype-a)
  launch -qaRoute add/type; sleep 4
  l=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'addSearchField' | head -1); echo "foldtype A field: $l"
  read -r x y w h <<<"$(echo "$l" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  ')"
  [ -n "${x:-}" ] && sim-use tap -x "$(python3 -c "print(int($x+$w/2))")" -y "$(python3 -c "print(int($y+$h/2))")" --device "$UDID" >/dev/null 2>&1; sleep 5
  snap foldtype A-0-closed-after-tap; fk A-0-closed-after-tap; ftloop A ;; esac
  case "$s" in foldtype|foldtype-b)
  launch -qaRoute add/picked/elden+ring; sleep 8; snap foldtype B-0-closed-start; fk B-0-closed-start; ftloop B ;; esac ;;
tabpick) # Quinn (Sam 28 Dec): a typed query with a row picked by tap survives the fold into Tabletop. Closed std keyboard up (route add/picked/co: one game already picked, query co), tap the first result row, "Add 2 games", fold to Tabletop, read "Add 2 games" + the row's selected state + the query.
  launch -qaRoute add/picked/co -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 9
  u0=$(sim-use ui --device "$UDID" 2>/dev/null); snap tabpick 1-before
  echo "tabpick before: $(echo "$u0" | grep -E 'addPicked|addRow|addSearchField' | cut -c1-170 | tr '\n' '|')"
  fr=$(echo "$u0" | grep -E '#addRow' | head -1 | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ')
  cx=$(echo "$fr" | awk '{printf "%d", $1+$3/2}'); cy=$(echo "$fr" | awk '{printf "%d", $2+$4/2}')
  if [ -z "$fr" ]; then echo "tabpick INVALID: no #addRow before tap"; FAILED="$FAILED tabpick-norow"; else
    echo "tabpick tapping row at $cx,$cy"; sim-use tap -x $cx -y $cy --device "$UDID" >/dev/null 2>&1; sleep 3; snap tabpick 2-after-tap
    u1=$(sim-use ui --device "$UDID" 2>/dev/null); echo "tabpick after tap: $(echo "$u1" | grep -E 'addPicked|addRow|addSearchField|addstate' | cut -c1-170 | tr '\n' '|')"
    fold 90 portrait || { echo "tabpick FOLD FAILED"; FAILED="$FAILED tabpick-fold"; }
    sleep 14; snap tabpick 3-tabletop
    u2=$(sim-use ui --device "$UDID" 2>/dev/null); echo "tabpick tabletop: $(echo "$u2" | head -1 | cut -c1-60) | $(echo "$u2" | grep -E 'addPicked|addRow|addSearchField|addstate' | cut -c1-170 | tr '\n' '|')"
    echo "tabpick tabletop bar: $(echo "$u2" | grep -oE 'Add [0-9]+ games?' | head -1)"
  fi ;;
tabclose3|tabclose3-*) # Quinn (Sam 28 Dec): Add-open fold to Tabletop then Close, until 3 VALID folds (max 6 tries). Valid = outline says 669x951 AND #close listed (Add up in Tabletop) before Close; Close tapped by its frame read just before the tap (never blind); Add gone (no #close) after the tap. Then read epoch + qaArrange trail and every Library control; PASS = all y>=504. Invalid tries are named and not counted.
  tcs=UICTContentSizeCategoryL; case "$s" in tabclose3-ax5) tcs=$AX5;; esac
  tcv=0; tcp=0; tcn=0
  while [ "$tcv" -lt 3 ] && [ "$tcn" -lt 6 ]; do
    tcn=$((tcn+1)); k=$tcn
    launch -qaRoute add/picked/elden+ring -UIPreferredContentSizeCategoryName $tcs; sleep 8
    fold 90 portrait || { echo "tabclose3 try $k INVALID: FOLD FAILED"; continue; }
    u1=""; cl=""; for t in 1 2 3 4 5 6; do sleep 4; u1=$(sim-use ui --device "$UDID" 2>/dev/null); if echo "$u1" | grep -q '669x951' && echo "$u1" | grep -qE '#close '; then cl=$(echo "$u1" | grep -E '#close ' | head -1); break; fi; done
    snap tabclose3 "$k-1-tabletop"; echo "$u1" > "$OUT/tabclose3-$k-a1-outline.txt"
    [ -n "$cl" ] || { echo "tabclose3 try $k INVALID: Add not up in Tabletop 669x951 after 24 s (no #close / wrong size)"; continue; }
    echo "tabclose3 try $k behind-sheet epoch: $(echo "$u1" | grep -o 'qa-arrange epoch=[0-9]*' | head -1)"; echo "tabclose3 try $k behind-sheet trail: $(echo "$u1" | grep -o 'qaArrange[^"]*' | head -3)"
    # read the Close frame again right before the tap
    u1b=$(sim-use ui --device "$UDID" 2>/dev/null); cl2=$(echo "$u1b" | grep -E '#close ' | head -1); [ -n "$cl2" ] && cl=$cl2
    fr=$(echo "$cl" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ')
    cx=$(echo "$fr" | awk '{printf "%d", $1+$3/2}'); cy=$(echo "$fr" | awk '{printf "%d", $2+$4/2}')
    echo "tabclose3 try $k Close frame: $fr tap $cx,$cy"
    sim-use tap -x $cx -y $cy --device "$UDID" >/dev/null 2>&1
    gone=0; u2=""; for t in 1 2 3 4 5; do sleep 3; u2=$(sim-use ui --device "$UDID" 2>/dev/null); if echo "$u2" | grep -q '669x951' && ! echo "$u2" | grep -qE '#close '; then gone=1; break; fi; done
    if [ "$gone" != 1 ]; then snap tabclose3 "$k-2-after-close"; echo "tabclose3 try $k INVALID: Close tap missed (#close still listed or size not 669x951)"; continue; fi
    sleep 3; u2=$(sim-use ui --device "$UDID" 2>/dev/null); snap tabclose3 "$k-2-after-close"; echo "$u2" > "$OUT/tabclose3-$k-a3-outline.txt"
    tcv=$((tcv+1))
    echo "tabclose3 valid $tcv (try $k) after-close epoch: $(echo "$u2" | grep -o 'qa-arrange epoch=[0-9]*' | head -1)"; echo "tabclose3 valid $tcv after-close trail: $(echo "$u2" | grep -o 'qaArrange[^"]*' | head -3)"
    miny=$(echo "$u2" | grep -E '#deckStepPrevious|#tabletopSearch|#tile-' | grep -o '([0-9.]*,[0-9.]* ' | tr -d '(' | cut -d, -f2 | cut -d. -f1 | sort -n | head -1)
    cnt=$(echo "$u2" | grep -cE '#deckStepPrevious|#tabletopSearch|#tile-')
    echo "tabclose3 valid $tcv Library controls: $cnt listed, lowest y=${miny:-none}"
    rl=$(echo "$u2" | grep -E '#rail.add|#settingsButton|"Library"' | grep -o '"[A-Za-z ]*"  [^(]*([0-9]*,[0-9]*' | tr '\n' ';'); raily=$(echo "$u2" | grep -E '#rail.add' | grep -o '([0-9]*,[0-9]*' | tr -d '(' | cut -d, -f2 | head -1)
    echo "tabclose3 valid $tcv rail: ${rl:-none} (rail Add must be y>=496; it is y=${raily:-none})"
    [ -n "$raily" ] && [ "$raily" -ge 496 ] || miny=0
    if [ "${cnt:-0}" -ge 2 ] && [ -n "$miny" ] && [ "$miny" -ge 504 ]; then tcp=$((tcp+1)); echo "tabclose3 valid $tcv RESULT: PASS"; else echo "tabclose3 valid $tcv RESULT: WRONG-OR-UNREAD (see still)"; fi
  done
  echo "tabclose3 SUMMARY: valid folds $tcv of 3, passed $tcp, tries $tcn"
  [ "$tcv" -ge 3 ] || FAILED="$FAILED tabclose3-fewer-than-3-valid:$tcv" ;;
tabclose|tabclose-*) # Quinn (Nadia/Sam 28 Dec): Library in Tabletop at std. (a) Add open with a typed search in Closed, fold to Tabletop, settle, tap Close, shoot the Library; (b) Library only, fold to Tabletop, shoot. Prints every tappable element with its y (upper half is y < 496; a Library element under 496 is fine).
  tcs=UICTContentSizeCategoryL; case "$s" in tabclose-ax5) tcs=$AX5;; esac
  for v in ${TABCLOSE_V:-a b}; do
    case $v in a) launch -qaRoute add/picked/elden+ring -UIPreferredContentSizeCategoryName $tcs; sleep 8;;
               b) launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $tcs; sleep 8;; esac
    fold 90 portrait || continue; sleep 14; snap tabclose "$v-1-tabletop"
    if [ $v = a ]; then
      cl=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E '#close ' | head -1); echo "tabclose a close: ${cl:-NONE}"
      cx=$(echo "$cl" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $1+$3/2}')
      cy=$(echo "$cl" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $2+$4/2}')
      [ -n "$cx" ] || { cx=555; cy=526; echo "tabclose a: Close not in outline (read incomplete, still shows it); tapping its usual centre 555,526"; }; sim-use tap -x $cx -y $cy --device "$UDID" >/dev/null 2>&1; sleep 6
      snap tabclose "a-2-after-close"
    fi
    echo "tabclose $v epoch: $(sim-use ui --device "$UDID" 2>/dev/null | grep -o 'qa-arrange epoch=[0-9]*' | head -1)"
    for t in 0 5; do sleep $t; echo "tabclose $v read +${t}s: tappable elements (fold 0-669 inner, upper half is y<496):"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|RadioButton|TextField|SearchField|#tile-|#tabletopSearch|#librarySearch|Previous|Next' | cut -c1-140 | head -30 | sed "s/^/tabclose $v: /"; done
    snap tabclose "$v-3-end"
  done ;;
tourdead|tourdead-*) # Quinn (Max, #1143 mf-02): tour dead end, Dome Keeper (igdb 200611). tourdead-<std|ax5>-<closed|tabletop>; default all four. Stills: 1 step after Add, 2 Library with alerts offer after Done, 3 (Closed only) Book prompt after Not now.
  for v in std-closed ax5-closed std-tabletop ax5-tabletop; do
    case "$s" in tourdead-*) [ "tourdead-$v" = "$s" ] || continue ;; esac
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5 ;; esac
    for part in step done; do
      rt=tour/deadend/200611; [ $part = done ] && rt=tour/deadend/200611/done
      launch -qaRoute $rt -UIPreferredContentSizeCategoryName $sz; sleep 8
      case "$v" in *tabletop) fold 90 portrait || { echo "tourdead $v: FOLD FAILED"; continue; }; sleep 14 ;; esac
      snap tourdead "$v-$part"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-140 | head -26 | sed "s/^/tourdead $v $part: /"
      if [ $part = done ]; then
        nn=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E '"Not now"' | head -1); echo "tourdead $v not-now: ${nn:-NONE}"
        nx=$(echo "$nn" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $1+$3/2}'); ny=$(echo "$nn" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $2+$4/2}')
        if [ -n "$nx" ]; then sim-use tap -x $nx -y $ny --device "$UDID" >/dev/null 2>&1; sleep 5; snap tourdead "$v-after-not-now"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-140 | head -26 | sed "s/^/tourdead $v after-not-now: /"; fi
      fi
    done
  done ;;
swipeprobe|swipeprobe-*) # Quinn diagnostic (#1158): which sim-use swipe start pops the pushed game page? swipeprobe-<openp|open|book|tabletop>; default openp. For each start x: fresh launch demo, fold, push Control from the Library, swipe from x,y to ~85% of the width over 0.8 s, then print whether the Library tile is back (popped) or the page title is still there.
  vs="openp"; case "$s" in swipeprobe-*) vs="${s#swipeprobe-}";; esac
  for v in $vs; do
    W=951; case "$v" in tabletop|openp) W=669 ;; esac
    y=300; case "$v" in tabletop|openp) y=700 ;; esac
    lim=640; case "$v" in tabletop) lim=930;; openp) lim=840;; esac
    for xd in 0:0.8 5:0.8 5:3 12:3 0:3; do
      x=${xd%%:*}; dur=${xd##*:}
      launch -qaRoute demo -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 8
      case "$v" in openp) fold 180 portrait || { echo "swipeprobe $v: FOLD FAILED"; continue 2; }; sleep 12 ;; open) fold 180 landscape-left || { echo "swipeprobe $v: FOLD FAILED"; continue 2; }; sleep 12 ;; book) fold 120 landscape-left || { echo "swipeprobe $v: FOLD FAILED"; continue 2; }; sleep 12 ;; tabletop) fold 90 portrait || { echo "swipeprobe $v: FOLD FAILED"; continue 2; }; sleep 14 ;; esac
      for k in 1 2 3 4 5; do
        e=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E '#tile-control-resonant' | head -1)
        ex=$(echo "$e" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $1+$3/2}'); ey=$(echo "$e" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $2+$4/2}')
        if [ -n "$ex" ] && [ "$ey" -gt 60 ] && [ "$ey" -lt "$lim" ]; then sim-use tap -x $ex -y $ey --device "$UDID" >/dev/null 2>&1; break; fi
        case "$v" in tabletop|openp) sim-use swipe --from 300,900 --to 300,600 --duration 0.5 --device "$UDID" >/dev/null 2>&1;; *) sim-use swipe --from 300,560 --to 300,200 --duration 0.5 --device "$UDID" >/dev/null 2>&1;; esac
      done
      sleep 8
      pre=$(sim-use ui --device "$UDID" 2>/dev/null | grep -c 'CONTROL Resonant')
      snap swipeprobe "$v-x$x-d$dur-0-before"
      sim-use swipe --from $x,$y --to $((W*85/100)),$y --duration $dur --device "$UDID" >/dev/null 2>&1; sleep 4
      tile=$(sim-use ui --device "$UDID" 2>/dev/null | grep -c '#tile-control-resonant'); rel=$(sim-use ui --device "$UDID" 2>/dev/null | grep -c 'CONTROL Resonant')
      snap swipeprobe "$v-x$x-d$dur-1-after"
      echo "swipeprobe $v from x=$x y=$y dur=$dur: page lines before=$pre; after: tile-control-resonant lines=$tile, page lines=$rel (tile>0 and page=0 means popped)"
    done
  done ;;
swipeback|swipeback-*) # Quinn (Theo, #1158 bug-261): swipe back from Control's game page, frames DURING the swipe. swipeback-<std|ax5>-<open|book|tabletop>; default std-open ax5-open. Parts: cancel (short drag, released early), slow (8 s edge drag, burst of stills while it moves), flick (0.15 s). A burst of screenshots runs while sim-use swipe runs in the background (its own overhead is seconds), frames are numbered in time order.
  vs="std-open ax5-open"; case "$s" in swipeback-*) vs="${s#swipeback-}";; esac
  for v in $vs; do
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5 ;; esac
    W=951; case "$v" in *tabletop|*openp) W=669 ;; esac
    for part in cancel slow flick; do
      launch -qaRoute demo -UIPreferredContentSizeCategoryName $sz; sleep 8
      case "$v" in *openp) fold 180 portrait || { echo "swipeback $v: FOLD FAILED"; continue 2; }; sleep 12 ;; *open) fold 180 landscape-left || { echo "swipeback $v: FOLD FAILED"; continue 2; }; sleep 12 ;; *book) fold 120 landscape-left || { echo "swipeback $v: FOLD FAILED"; continue 2; }; sleep 12 ;; *tabletop) fold 90 portrait || { echo "swipeback $v: FOLD FAILED"; continue 2; }; sleep 14 ;; esac
      # the page must be PUSHED (a route straight to a game page has nothing to pop): tap Control's tile in the demo Library, scrolling if it is below the fold
      lim=640; case "$v" in *tabletop) lim=930;; *openp) lim=840;; esac
      for k in 1 2 3 4 5; do
        e=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E '#tile-control-resonant' | head -1)
        ex=$(echo "$e" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $1+$3/2}'); ey=$(echo "$e" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $2+$4/2}')
        if [ -n "$ex" ] && [ "$ey" -gt 60 ] && [ "$ey" -lt "$lim" ]; then echo "swipeback $v $part tile at $ex,$ey"; sim-use tap -x $ex -y $ey --device "$UDID" >/dev/null 2>&1; break; fi
        case "$v" in *tabletop|*openp) sim-use swipe --from 300,900 --to 300,600 --duration 0.5 --device "$UDID" >/dev/null 2>&1;; *) sim-use swipe --from 300,560 --to 300,200 --duration 0.5 --device "$UDID" >/dev/null 2>&1;; esac; sleep 2
      done
      sleep 8
      snap swipeback "$v-$part-0-rest"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-140 | head -24 | sed "s/^/swipeback $v $part rest: /"
      y=300; case "$v" in *tabletop|*openp) y=700 ;; esac
      case "$part" in
        cancel) to=$((W*22/100)); dur=6 ;;
        slow) to=$((W*92/100)); dur=8 ;;
        flick) to=$((W*80/100)); dur=0.15 ;;
      esac
      d=$(did); [ "$d" = 3 ] && nm=inner || nm=outer
      ( sim-use swipe --from 2,$y --to $to,$y --duration $dur --device "$UDID" >/dev/null 2>&1 ) &
      sp=$!
      for i in $(seq 1 24); do
        xcrun simctl io "$UDID" screenshot --display=$d "$OUT/$SHA-swipeback-$v-$part-f$(printf %02d $i)-t$(( $(date +%s) - MARK ))s-$nm-shot.png" >/dev/null 2>&1
        if ! kill -0 $sp 2>/dev/null && [ $i -gt 3 ]; then break; fi
      done
      wait $sp 2>/dev/null; sleep 4
      snap swipeback "$v-$part-9-after"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-140 | head -16 | sed "s/^/swipeback $v $part after: /"
    done
  done ;;
alertsdump) # Quinn (Max, Iris on #1143): is the alerts offer's "Not now" in the outline at Closed std? Route alerts (N-1 card), full outline lines for the offer, still, and a scrolled still.
  for v in std ax5; do
    sz=UICTContentSizeCategoryL; [ $v = ax5 ] && sz=$AX5
    launch -qaRoute alerts -UIPreferredContentSizeCategoryName $sz; sleep 8
    snap alertsdump "$v-1"; sim-use ui --device "$UDID" 2>/dev/null | cut -c1-170 | head -70 | sed "s/^/alertsdump $v full: /"
    nn=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E '"Not now"|"Turn on alerts"'); echo "alertsdump $v offer buttons: ${nn:-NONE}"
    sim-use swipe --from 233,560 --to 233,200 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap alertsdump "$v-2-scrolled"
    nn=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E '"Not now"|"Turn on alerts"'); echo "alertsdump $v offer buttons scrolled: ${nn:-NONE}"
  done ;;
upcomingorder) # Quinn (Max, #1153 bug-259): library/upcoming (UpcomingView, live feed), Closed std. Scrolls 14 steps; every step a still and the lines that carry a date or a Coming/Early access caption, so the order can be read top to bottom.
  launch -qaRoute library/upcoming -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 25
  for k in $(seq 0 13); do
    snap upcomingorder "std-closed-$(printf %02d $k)"
    sim-use ui --device "$UDID" 2>/dev/null | grep -E '"[^"]*(Coming|Early access|Q[1-4] 20|20[0-9][0-9]|Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[^"]*"' | grep -vE 'Checked|Heading  "Library"|qa-' | cut -c1-170 | sed "s/^/upcomingorder $k: /"
    sim-use swipe --from 233,560 --to 233,220 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2
  done ;;
offercard|offercard-*) # Quinn (#1162, issue #1161): the alerts card AFTER THE TILES (topCards) on the demo Library. offercard-<std|ax5>-<closed|book|tabletop>; default ax5-book ax5-closed ax5-tabletop std-book. Scrolls in short steps until Not now is listed whole on screen, then a still; VALID/VOID printed per variant.
  vs="ax5-book ax5-closed ax5-tabletop std-book"; case "$s" in offercard-*) vs="${s#offercard-}";; esac
  for v in $vs; do
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5;; esac
    launch -qaRoute demo -UIPreferredContentSizeCategoryName $sz; sleep 7
    case "$v" in
      *book) fold 120 landscape-left || { echo "offercard $v: VOID, FOLD FAILED"; continue; }; sleep 12; sx=230; sa=480; sb=360; lo=20; hi=640 ;;
      *tabletop) fold 90 portrait || { echo "offercard $v: VOID, FOLD FAILED"; continue; }; sleep 14; sx=300; sa=880; sb=760; lo=500; hi=935 ;;
      *) sx=190; sa=520; sb=400; lo=20; hi=660 ;;
    esac
    ok=no
    for k in $(seq 1 24); do
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      y=$(echo "$ui" | grep '"Not now"' | head -1 | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '(),x' '    ' | awk '{printf "%d %d", $2, $2+$4}')
      t=$(echo "$ui" | grep 'Button  "Turn on alerts"' | head -1 | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '(),x' '    ' | awk '{printf "%d", $2}')
      if [ -n "$y" ] && [ -n "$t" ] && [ "${y#* }" -le $((hi-50)) ] && [ "$t" -ge "$lo" ]; then ok=yes; break; fi
      sim-use swipe --from $sx,$sa --to $sx,$sb --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    snap offercard "$v-card"; echo "$ui" | grep -E 'foldAudit|Know when|Turn on alerts|Not now' | cut -c1-170 | sed "s/^/offercard $v: /"
    [ "$ok" = yes ] && echo "offercard $v: VALID, card on screen after $k steps" || echo "offercard $v: VOID, both buttons never on screen together"
  done ;;
tourreal|tourreal-ax5) # Quinn (Nadia, #1143 with #1144): the REAL first run with no -qaRoute (QA launches hold the Book prompt back on the first-update path). Fresh install, Closed std: welcome, pick one game, Add, the tip, Got it, the alerts offer, Not now, then the Book prompt about 1 s later.
  trsz=UICTContentSizeCategoryL; [ "$s" = tourreal-ax5 ] && trsz=$AX5
  app=$(xcrun simctl get_app_container "$UDID" $B app); rm -rf /tmp/tourreal; mkdir -p /tmp/tourreal; cp -R "$app" /tmp/tourreal/App.app
  xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; xcrun simctl uninstall "$UDID" $B; xcrun simctl install "$UDID" /tmp/tourreal/App.app || { echo "tourreal: REINSTALL FAILED"; continue; }
  trtap() { # $1 = egrep on the outline line; taps its centre, waiting up to 30 s for it
    local k ln fr x y w h; for k in $(seq 1 15); do ln=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1); [ -n "$ln" ] && break; sleep 2; done
    echo "tourreal tap $1: ${ln:-NOT LISTED}"; [ -n "$ln" ] || return 1
    fr=$(echo "$ln" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  '); read -r x y w h <<<"$fr"
    sim-use tap -x "$(python3 -c "print(int($x+$w/2))")" -y "$(python3 -c "print(int($y+$h/2))")" --device "$UDID" >/dev/null 2>&1; }
  trout() { sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-150 | head -40 | sed "s/^/tourreal $1: /"; }
  launch -UIPreferredContentSizeCategoryName $trsz; snap "$s" 0-welcome
  trtap '"Take the tour"' || { trout welcome; continue; }; sleep 5
  trtap '#tourPick-dawnwalker' || trtap '#tourPick-[a-z0-9]' || { trout pick; snap "$s" 1-pick; continue; }
  sleep 2; snap "$s" 1-picked; trtap '#tourPickAdd' || { trout pick; continue; }
  for k in $(seq 1 15); do sim-use ui --device "$UDID" 2>/dev/null | grep -q '#tourTipGotIt' && break; sleep 2; done
  snap "$s" 2-tip; trout tip
  if [ "$s" = tourreal-ax5 ]; then sleep 20; snap "$s" 2b-tip-20s-untouched; trout tip20; fi # Jun's fault 5: does the first tip stay with nothing pressed?
  sleep 6
  trtap '#tourTipGotIt' || continue; sleep 4; snap "$s" 3-offer; trout offer
  trtap '#tourAlertsNotNow' || continue; echo "tourreal: Not now tapped $(date -u +%H:%M:%SZ)"; sleep 3; snap "$s" 4-after-not-now-3s; trout after; sleep 25; snap "$s" 5-later ;;
splitrest) # Quinn (#1158 bug-261): does the Open two-page split survive a page pushed ON TOP of the game page? The break page is pushed over it, and iOS slides the page underneath left. Open landscape std: break page, Back (game page), tap the "Since your break" row (break page again), Back, then once more with an edge swipe. The two columns must sit where they sat the first time.
  launch -qaRoute comeback/dawnwalker -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 6
  fold 180 landscape-left || { echo "splitrest: FOLD FAILED"; continue; }; sleep 12; snap splitrest 0-break-page
  srtap() { local k ln x y; for k in 1 2 3 4 5; do ln=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1); [ -n "$ln" ] && break; sleep 2; done; echo "splitrest tap $1: ${ln:-NOT LISTED}"; [ -n "$ln" ] || return 1
    read -r x y <<<"$(echo "$ln" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}')"; sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; }
  srcols() { sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Heading|Button|TextField' | cut -c1-150 | head -40 | sed "s/^/splitrest $1: /"; }
  srtap '#comebackBack' || { srcols no-back; continue; }; sleep 4; snap splitrest 1-game-page-after-back; srcols first
  srtap '#comebackRow' || { srcols no-row; continue; }; sleep 4; snap splitrest 2-break-page-again
  srtap '#comebackBack' || continue; sleep 4; snap splitrest 3-game-page-after-second-back; srcols second
  srtap '#comebackRow' || continue; sleep 4
  sim-use swipe --from 1,330 --to 800,330 --duration 1.0 --device "$UDID" >/dev/null 2>&1; sleep 4; snap splitrest 4-after-edge-swipe; srcols swipe ;;
outsideproof) # Quinn (#1151 t-081): what a build made with PLAYSCRIBE_OUTER_COVER=NO says and shows: its Info.plist, every Settings row top to bottom, and the tour's outer cover step. Run on a ref with NO, and on main for comparison.
  app=$(xcrun simctl get_app_container "$UDID" $B app)
  for k in PlayscribeOuterCover NSCameraUsageDescription; do echo "outsideproof plist $k: $(/usr/libexec/PlistBuddy -c "Print :$k" "$app/Info.plist" 2>&1)"; done
  launch -qaRoute settings/outer; sleep 3; snap outsideproof 1-settings-outer-route
  launch -qaRoute settings; sleep 3; : > /tmp/op.txt
  for i in $(seq 1 24); do sim-use ui --device "$UDID" 2>/dev/null | grep -oE '(Button|Switch|Toggle|StaticText|Heading|CheckBox|Link) +"[^"]*"' >> /tmp/op.txt; sim-use swipe --from 20,560 --to 20,260 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1; done
  snap outsideproof 2-settings-end; awk '!s[$0]++' /tmp/op.txt | sed 's/^/outsideproof row: /'
  echo "outsideproof rows naming the outer display, cover or camera: $(awk '!s[$0]++' /tmp/op.txt | grep -ciE 'outer|cover|camera')"
  launch -qaRoute tour/outer; sleep 6; snap outsideproof 3-tour-outer-route
  sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading' | cut -c1-140 | sed 's/^/outsideproof tour: /' ;;
keepview|keepview-*) # Quinn (#1177, Iris hold): the hourly-checks card (keep-current route), scroll in small steps until BOTH card buttons are whole on screen, then a still. keepview-<std|ax5>-<closed|landscape|book|tabletop|openl>; default ax5-book.
  vs="ax5-book"; case "$s" in keepview-*) vs="${s#keepview-}";; esac
  for v in $vs; do
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5;; esac; ori=portrait; case "$v" in *landscape) ori=landscape;; esac
    launch -qaRoute keep-current -qaOrientation $ori -UIPreferredContentSizeCategoryName $sz; sleep 6
    sx=200; sa=500; sb=420; lo=40; hi=640
    case "$v" in *landscape) sa=360; sb=280; hi=430 ;;
      *book) fold 120 landscape-left || { echo "keepview $v: FOLD FAILED"; continue; }; sleep 10; sx=200; sa=520; sb=440; lo=20; hi=630 ;;
      *openl) fold 180 landscape-left || { echo "keepview $v: FOLD FAILED"; continue; }; sleep 10; sx=300; sa=520; sb=440; lo=20; hi=630 ;;
      *tabletop) fold 90 portrait || { echo "keepview $v: FOLD FAILED"; continue; }; sleep 12; sx=12; sa=860; sb=780; lo=496; hi=930 ;; esac
    case "$v" in ax5-closed|ax5-book) sx=8;; esac # the margin: a swipe that starts on the Sort chip opens its menu (run 52670754473)
    ok=no; for k in $(seq 0 40); do
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      ok=$(echo "$ui" | grep -E 'Button +"(Turn on, sends|Not now, )[^"]*"' | python3 -c "
import re,sys
r=[tuple(map(float,m)) for l in sys.stdin for m in re.findall(r'\((-?[\d.]+),(-?[\d.]+) ([\d.]+)x([\d.]+)\)',l)[-1:]]
print('yes' if len(r)>=2 and all(y>=$lo and y+h<=$hi for x,y,w,h in r) else 'no')")
      [ "$ok" = yes ] && break
      ty=$(echo "$ui" | grep -E 'Button +"Turn on, sends' | grep -o '([0-9.-]*,[0-9.-]*' | tail -1 | cut -d, -f2); echo "keepview $v step $k: turn-on y=${ty:-none}"
      # Gone past the card (its button is above the visible part): come back in smaller steps.
      if [ -n "$ty" ] && [ "${ty%.*}" -lt $lo ]; then sim-use swipe --from $sx,$sb --to $sx,$((sb+50)) --duration 0.8 --device "$UDID" >/dev/null 2>&1
      else sim-use swipe --from $sx,$sa --to $sx,$sb --duration 0.5 --device "$UDID" >/dev/null 2>&1; fi; sleep 1.5; done
    echo "keepview $v: both buttons whole: $ok after $k swipes"; echo "$ui" | grep -E 'Check your games|Turn on|Not now|take up to|random code' | cut -c1-170 | sed "s/^/keepview $v: /"; snap keepview "$v"
  done ;;
shelfqa|shelfqa-*) # Quinn (s-081 Shelf trial, points 2, 4, 6): run on the Shelf trial build. 2: no scroll, pull down or sideways swipe on the page may start going back. 6: a tile scrolled away, or a game opened from the deck, slides (zooms=false in the trace). 4: with the system's Reduce Motion on, open and Back are filmed as frames.
  vs="closed openl"; case "$s" in shelfqa-*) vs="${s#shelfqa-}";; esac
  sqtap() { local k ln x y; for k in 1 2 3 4 5; do ln=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1); [ -n "$ln" ] && break; sleep 2; done; echo "shelfqa $v tap $1: ${ln:-NOT LISTED}" | cut -c1-170; [ -n "$ln" ] || return 1
    read -r x y <<<"$(echo "$ln" | grep -oE '\(-?[0-9.]+,-?[0-9.]+ [0-9.]+x[0-9.]+\)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}')"; sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; }
  sqat() { local u; u=$(sim-use ui --device "$UDID" 2>/dev/null); if echo "$u" | grep -q '#gameBack'; then echo "shelfqa $v $1: GAME PAGE"; elif echo "$u" | grep -q '#tile-'; then echo "shelfqa $v $1: LIBRARY"; else echo "shelfqa $v $1: other: $(echo "$u" | grep -E 'Heading' | head -2 | cut -c1-90 | tr '\n' ';')"; fi; }
  sqtrace() { local c; c=$(xcrun simctl get_app_container "$UDID" $B data 2>/dev/null); sed "s/^/shelfqa $v trace $1: /" "$c/Documents/qa-shelf.txt" 2>/dev/null | tail -12; rm -f "$c/Documents/qa-shelf.txt"; }
  sqtile() { local k; for k in 1 2 3 4 5 6; do sim-use ui --device "$UDID" 2>/dev/null | grep '#tile-control-resonant' | grep -oE '\(-?[0-9]+,-?[0-9]+' | tr -d '(' | awk -F, -v lo=$ty0 -v hi=$ty1 '{exit !($2>=lo && $2<=hi)}' && return 0; sim-use swipe --from $mx,$((ym+40)) --to $mx,$((ym-60)) --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; done; }
  for v in $vs; do
    mx=200; ym=430; ty0=40; ty1=420; hx0=80; hx1=360; hy=180
    launch -qaRoute demo -qaShelfTrace YES; sleep 6
    case "$v" in openl) fold 180 landscape-left || { echo "shelfqa $v: FOLD FAILED"; continue; }; sleep 12; hx1=420; ym=400; ty1=440;; esac
    sqtrace start >/dev/null; sqtile; sqtap '#tile-control-resonant' || continue; sleep 4; sqat opened; sqtrace opened; snap shelfqa "$v-1-page"
    # Point 2, each from the middle of the page, never the edge.
    sim-use swipe --from $mx,$((ym-150)) --to $mx,$((ym+120)) --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 3; sqat "after a pull down at the top"; snap shelfqa "$v-2-after-pull-down"
    sqat x >/dev/null; sim-use swipe --from $mx,$((ym+100)) --to $mx,$((ym-150)) --duration 0.4 --device "$UDID" >/dev/null 2>&1; sleep 3; sqat "after a scroll down the page"
    sim-use swipe --from $mx,$((ym-120)) --to $mx,$((ym+150)) --duration 0.15 --device "$UDID" >/dev/null 2>&1; sleep 3; sqat "after a fast flick back up"
    sim-use swipe --from $hx0,$hy --to $hx1,$hy --duration 0.4 --device "$UDID" >/dev/null 2>&1; sleep 3; sqat "after a sideways swipe on the hero"; snap shelfqa "$v-3-after-sideways"
    sqtrace gestures
    # Point 6a: opened from the deck, not a tile.
    launch -qaRoute demo -qaShelfTrace YES; sleep 4; [ "$v" = openl ] && { fold 180 landscape-left; sleep 10; }
    sqtrace start >/dev/null; sqtap '#deckCard|#heroCard|, version 1\.2\.1' ; sleep 4; sqat "opened from the deck"; sqtrace deck
    # Point 6b: opened from the Updates tab.
    launch -qaRoute demo -qaShelfTrace YES; sleep 4; [ "$v" = openl ] && { fold 180 landscape-left; sleep 10; }
    sqtap '#arrow.down.circle'; sleep 3; sqtrace start >/dev/null; sqtap 'Button +"CONTROL Resonant|Button .*CONTROL Resonant'; sleep 4; sqat "opened from Updates"; sqtrace updates
  done
  # Point 4: Reduce Motion, the system's own setting, read by the app at launch.
  v=reduce; xcrun simctl spawn "$UDID" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true; mx=200; ym=430; ty0=40; ty1=420
  launch -qaRoute demo -qaShelfTrace YES; sleep 6; sqtile
  for step in open back; do
    f=/tmp/shelfqa-$step.mov; rm -f $f; xcrun simctl io "$UDID" recordVideo --display=$(did) --codec h264 --force $f >/dev/null 2>&1 & rp=$!; sleep 3
    if [ $step = open ]; then sqtap '#tile-control-resonant'; else sqtap '#gameBack'; fi; sleep 3; kill -INT $rp; wait $rp 2>/dev/null
    sqat "$step done"; ffmpeg -loglevel error -y -i $f -vf "mpdecimate,scale=233:-1,tile=8x3" -frames:v 1 "$OUT/$SHA-shelfqa-reduce-$step-frames-shot.png" || echo "shelfqa reduce $step: no frames"
  done; sqtrace reduce
  xcrun simctl spawn "$UDID" defaults write com.apple.Accessibility ReduceMotionEnabled -bool false ;;
deldata|deldata-*) # Quinn (#1159 s-081-delete-my-data): the Settings row, the confirm and the failure alert (-qaDeleteFails YES), Closed and Book, std and AX5; then a real delete in Closed std (no key on a simulator, so nothing is sent): first run with the done line, what is left on disk, and a relaunch.
  vs="std-closed ax5-closed std-book ax5-book done"; case "$s" in deldata-*) vs="${s#deldata-}";; esac
  ddbtn() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | grep -oE '\(-?[0-9.]+,-?[0-9.]+ [0-9.]+x[0-9.]+\)' | "${2:-tail}" -1 | tr '()x,' '    ' | awk '{printf "%d %d %d %d", $1+$3/2, $2+$4/2, $2, $2+$4}'; }
  ddlist() { sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText|Alert|Sheet' | grep -vE 'qa-|probe|fold-cross' | cut -c1-190 | head -${2:-25} | sed "s/^/deldata $v $1: /"; }
  for v in $vs; do
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5;; esac; fl="-qaDeleteFails YES"; rt="settings"; [ "$v" = done ] && fl=""
    launch -qaRoute $rt $fl -UIPreferredContentSizeCategoryName $sz; sleep 4
    lo=60; hi=600; sx=20; case "$v" in *book) fold 120 landscape-left || { echo "deldata $v: FOLD FAILED"; continue; }; sleep 8; hi=590 ;; esac
    ok=no; for k in $(seq 0 60); do read -r x y a b <<<"$(ddbtn '#deleteMyData ')"; [ -n "${a:-}" ] && [ "$a" -ge $lo ] && [ "$b" -le $hi ] && { ok=yes; break; }
      if [ -n "${a:-}" ] && [ "$a" -lt $lo ]; then sim-use swipe --from $sx,300 --to $sx,380 --duration 0.6 --device "$UDID" >/dev/null 2>&1; elif [ -z "${a:-}" ]; then sim-use swipe --from $sx,570 --to $sx,130 --duration 0.25 --device "$UDID" >/dev/null 2>&1; else sim-use swipe --from $sx,520 --to $sx,360 --duration 0.5 --device "$UDID" >/dev/null 2>&1; fi; sleep 1; done
    echo "deldata $v: row whole: $ok after $k swipes, tap at ${x:-?},${y:-?}"; sleep 2; snap deldata "$v-1-row"; ddlist row 40 | grep -iE 'delete|remove|version'; [ $ok = yes ] || continue
    sim-use tap -x $x -y $y --device "$UDID" >/dev/null 2>&1; sleep 3; snap deldata "$v-2-confirm"; ddlist confirm
    read -r cx cy a b <<<"$(ddbtn "Button +\"(Delete my data, can|Delete\")" tail)"; echo "deldata $v: confirm button at ${cx:-NONE},${cy:-}"; [ -n "${cx:-}" ] || continue
    sim-use tap -x $cx -y $cy --device "$UDID" >/dev/null 2>&1; sleep 4; snap deldata "$v-3-after"; ddlist after
    if [ "$v" = done ]; then
      c=$(xcrun simctl get_app_container "$UDID" $B data); echo "deldata files left: $(cd "$c" && find Documents "Library/Application Support" Library/Caches tmp -type f 2>/dev/null | head -40 | tr '\n' ';')"
      echo "deldata state: $(python3 -c "import json,sys;d=json.load(open(sys.argv[1]));print({k:(len(v) if isinstance(v,(list,dict)) else v) for k,v in d.items()})" "$c/Library/Application Support/playscribe-state.json" 2>&1 | cut -c1-600)"
      xcrun simctl terminate "$UDID" $B; sleep 2; xcrun simctl launch "$UDID" $B >/dev/null; sleep 10; snap deldata done-4-relaunch; ddlist relaunch
    else read -r cx cy a b <<<"$(ddbtn 'Button +"Close"' tail)"; [ -n "${cx:-}" ] && sim-use tap -x $cx -y $cy --device "$UDID" >/dev/null 2>&1; sleep 2; ddlist after-close 40 | grep -iE 'delete my data|couldn';
      # The footer is two paragraphs (ceac8c15): at the largest text it needs its own stills.
      case "$v" in ax5*) for q in 1 2 3; do sim-use swipe --from $sx,480 --to $sx,200 --duration 2 --device "$UDID" >/dev/null 2>&1; sleep 2; snap deldata "$v-4-footer$q"; done;; esac; fi
  done ;;
offerpin|offerpin-*) # Quinn (#1180 bug-276): the PINNED alerts offer at AX5 (it stops at AX3 itself): its three lines must hold the whole heading. Closed portrait and Tabletop.
  for v in closed tabletop; do launch -qaRoute add-game-offer/dawnwalker/pill -UIPreferredContentSizeCategoryName $AX5; sleep 5
    [ $v = tabletop ] && { fold 90 portrait || { echo "offerpin $v: FOLD FAILED"; continue; }; sleep 20; }
    snap offerpin "ax5-$v"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Know when|Turn on alerts|Not now' | cut -c1-170 | sed "s/^/offerpin $v: /"; done ;;
clockset|clockset-*) # Quinn (#1179 bug-270, bug-273, Iris's list): the clock and Wi-Fi on every kind of page, light unless named. Each step prints the app's last tone line. clockset-<step> for one.
  L=UICTContentSizeCategoryL
  csshot() { snap clockset "$1"; xcrun simctl spawn "$UDID" log show --last 3m --info --style compact --predicate 'subsystem == "co.codeconnectors.playscribe" AND category == "tone"' 2>/dev/null | grep 'tone:' | tail -2 | sed "s/.*tone:/clockset $1 tone:/" | cut -c1-420; }
  cs() { # name size route [pose|-] [extra launch args]
    local n=$1 z=$2 r=$3 po=${4:--}; shift 4; [ "$s" = clockset ] || [ "$s" = "clockset-$n" ] || return 0
    case "$po" in land) launch -qaToneLog YES -qaRoute $r -qaOrientation landscape -UIPreferredContentSizeCategoryName $z "$@";; *) launch -qaToneLog YES -qaRoute $r -UIPreferredContentSizeCategoryName $z "$@";; esac; sleep 5
    case "$po" in tt) fold 90 portrait || { echo "clockset $n: FOLD FAILED"; return; }; sleep 10;; openp) fold 180 portrait || { echo "clockset $n: FOLD FAILED"; return; }; sleep 10;; book) fold 120 landscape-left || { echo "clockset $n: FOLD FAILED"; return; }; sleep 10;; esac
    csshot "$n"; }
  csscroll() { [ "$s" = clockset ] || [ "$s" = "clockset-$1" ] || return 0; local k; for k in $(seq 1 $4); do sim-use swipe --from "$2" --to "$3" --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 1; done; sleep 2; csshot "$1-scrolled"; }
  cs ax5-wukong-game $AX5 gamepage/wukong - -qaAppearance light
  cs ax5-wukong-break $AX5 comeback/wukong/bug - -qaAppearance light
  cs ax5-dawnwalker-game $AX5 gamepage/dawnwalker - -qaAppearance light
  cs ax5-wukong-game-dark $AX5 gamepage/wukong - -qaAppearance dark
  cs lib-domekeeper $L hero-art/200611 - -qaAppearance light
  cs lib-bright1 $L hero-art/135400 - -qaAppearance light
  cs lib-bright2 $L hero-art/381248 - -qaAppearance light
  cs lib-darkart $L demo - -qaAppearance light
  cs welcome $L first-run - -qaAppearance light
  cs pick $L tour/pick - -qaAppearance light
  cs empty $L first-run/skipped - -qaAppearance light
  cs game $L gamepage/dawnwalker - -qaAppearance light; csscroll game 200,560 200,200 2
  cs game-bright $L gamepage/minecraft - -qaAppearance light
  cs land-lib $L library/playing land -qaAppearance light
  cs land-game $L gamepage/dawnwalker land -qaAppearance light
  cs land-lib-ax5 $AX5 library/playing land -qaAppearance light
  cs land-game-ax5 $AX5 gamepage/dawnwalker land -qaAppearance light
  cs tt-wukong-break-ax5 $AX5 comeback/wukong/bug tt -qaAppearance light
  cs openp-update $L release/dawnwalker/dawnwalker@1.1 openp -qaAppearance light; csscroll openp-update 300,760 300,300 2
  cs lib-dark $L library/playing - -qaAppearance dark
  cs lib-book $L library/playing book -qaAppearance light ;;
posecards|posecards-*) # Quinn (#1182 bug-275): the pose tip card hugs its words and casts no shadow behind them; the tour card and a toast the same way. Light.
  pc() { local n=$1 z=$2 r=$3 po=$4; [ "$s" = posecards ] || [ "$s" = "posecards-$n" ] || return 0
    case "$po" in land) launch -qaRoute $r -qaOrientation landscape -qaAppearance light -UIPreferredContentSizeCategoryName $z;; *) launch -qaRoute $r -qaAppearance light -UIPreferredContentSizeCategoryName $z;; esac
    [ "$po" = tt ] && { fold 90 portrait || { echo "posecards $n: FOLD FAILED"; return; }; sleep 14; }
    sleep 3; snap posecards "$n"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'poseTip|tourCard|tourWelcome|Open your Duo|Button|Undo|Heading' | cut -c1-160 | head -14 | sed "s/^/posecards $n: /"; }
  L=UICTContentSizeCategoryL
  pc std-prompt $L tour/pose/prompt -; pc ax5-prompt $AX5 tour/pose/prompt -; pc ax5-prompt-land $AX5 tour/pose/prompt land
  pc std-tabletop $L tour/pose/tabletop tt; pc ax5-tabletop $AX5 tour/pose/tabletop tt
  pc std-welcome $L tour/welcome -; pc std-tourcard $L tour/2 -; pc std-toast $L quick/undo/hold -; pc ax5-toast $AX5 quick/undo/hold - ;;
sortpick|sortpick-*) # Quinn, #1184 bug-277: Library Sort and Genre at AX5 in Book open in the page, whole on the left page; picking one closes the list and sticks. Then Book std (menu), and AX5 in the other poses. sortpick-<pose>.
  vs="ax5-book std-book ax5-tabletop ax5-closed ax5-landscape ax5-openl ax5-openp"; case "$s" in sortpick-*) vs="${s#sortpick-}";; esac
  spf() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1 | grep -oE '\(-?[0-9.]+,-?[0-9.]+ [0-9.]+x[0-9.]+\)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d %d %d", $1+$3/2, $2+$4/2, $2, $2+$4}'; }
  splist() { sim-use ui --device "$UDID" 2>/dev/null | grep -E 'library(Sort|Genre)(Item|Menu)|Button +"(Recently|Date added|Release date|Name|All genres|Role|Simulator|Adventure|Hack|Shooter)' | cut -c1-170 | sed "s/^/sortpick $v $k $1: /"; }
  for v in $vs; do for k in Sort Genre; do
    sz=$AX5; case $v in std*) sz=UICTContentSizeCategoryL;; esac; ori=portrait; case $v in *landscape) ori=landscape;; esac
    launch -qaRoute demo -qaOrientation $ori -UIPreferredContentSizeCategoryName $sz; sleep 5; lo=20; hi=600; sa=500
    case $v in *book) fold 120 landscape-left;; *tabletop) fold 90 portrait; lo=496; hi=900; sa=820;; *openl) fold 180 landscape-left;; *openp) fold 180 portrait; lo=110; hi=820; sa=700;; *landscape) hi=430; sa=360;; esac || { echo "sortpick $v: FOLD FAILED"; continue; }
    sleep 8; ok=no; for q in $(seq 0 25); do read -r x y a b <<<"$(spf "#library${k}Menu")"; [ -n "${a:-}" ] && [ "$a" -ge $lo ] && [ "$b" -le $hi ] && { ok=yes; break; }
      if [ -n "${a:-}" ] && [ "$a" -lt $lo ]; then sim-use swipe --from 8,$((sa-80)) --to 8,$((sa-20)) --duration 1.5 --device "$UDID" >/dev/null 2>&1; else sim-use swipe --from 8,$sa --to 8,$((sa-70)) --duration 1.5 --device "$UDID" >/dev/null 2>&1; fi; sleep 1; done
    echo "sortpick $v $k: button whole: $ok after $q swipes at ${x:-?},${y:-?}"; [ $ok = yes ] || { snap sortpick "$v-$k-0-notfound"; continue; }
    sim-use tap -x $x -y $y --device "$UDID" >/dev/null 2>&1; sleep 3; snap sortpick "$v-$k-1-open"; splist open
    case $k in Sort) pat='"(Name|Date added)';; *) pat='"(Role-playing|Simulator|Adventure)';; esac
    read -r x y a b <<<"$(spf "Button +$pat|Item-(name|added|Role|Simulator|Adventure)")"; echo "sortpick $v $k: choice at ${x:-NONE},${y:-} (${a:-}..${b:-})"; [ -n "${x:-}" ] || continue
    sim-use tap -x $x -y $y --device "$UDID" >/dev/null 2>&1; sleep 3; snap sortpick "$v-$k-2-picked"; splist picked
  done; done ;;
pillgame) # Quinn, #1183 bug-280: a game page in Closed with the pill showing ends above it; std and AX5. The pill route shows the Library; a tile tap opens the game.
  for z in UICTContentSizeCategoryL $AX5; do n=std; [ $z = $AX5 ] && n=ax5; launch -qaRoute pill -UIPreferredContentSizeCategoryName $z; sleep 6
    for q in $(seq 1 25); do read -r x y a b <<<"$(sim-use ui --device "$UDID" 2>/dev/null | grep -E '#tile-(control-resonant|wukong|dawnwalker)' | head -1 | grep -oE '\(-?[0-9.]+,-?[0-9.]+ [0-9.]+x[0-9.]+\)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d %d %d", $1+$3/2, $2+60, $2, $2+$4}')"
      [ -n "${a:-}" ] && [ "$a" -ge 60 ] && [ "$a" -le 380 ] && break; sim-use swipe --from 8,500 --to 8,420 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 1; done
    echo "pillgame $n: tile at ${x:-none},${y:-none}; before the tap: $(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 newOnPS5Pill | cut -c1-130)"; sim-use tap -x ${x:-100} -y ${y:-300} --device "$UDID" >/dev/null 2>&1; sleep 4; snap pillgame "$n-1-top"
    for q in $(seq 1 22); do sim-use swipe --from 200,520 --to 200,90 --duration 0.2 --device "$UDID" >/dev/null 2>&1; done; sleep 3; snap pillgame "$n-2-end"
    sim-use ui --device "$UDID" 2>/dev/null | grep -E 'newOnPS5Pill|Button|StaticText' | tail -14 | cut -c1-150 | sed "s/^/pillgame $n: /"; done ;;
dateset|dateset-*) # Quinn, #1185 bug-271 + bug-274: the no-updates heading and whole dates at AX5. dateset-<step>.
  ds() { local n=$1 z=$2 r=$3 po=$4 sw=$5; [ "$s" = dateset ] || [ "$s" = "dateset-$n" ] || return 0
    launch -qaRoute $r -qaAppearance light -UIPreferredContentSizeCategoryName $z; sleep 5; [ "$po" = book ] && { fold 120 landscape-left || { echo "dateset $n: FOLD FAILED"; return; }; sleep 8; }
    snap dateset "$n"; local q; for ((q=1; q<=sw; q++)); do sim-use swipe --from 8,540 --to 8,240 --duration 2 --device "$UDID" >/dev/null 2>&1; sleep 2; snap dateset "$n-s$q"; done
    sim-use ui --device "$UDID" 2>/dev/null | grep -E 'since|20[0-9][0-9]|claim|get PS5' | cut -c1-170 | sed "s/^/dateset $n: /"; }
  L=UICTContentSizeCategoryL
  ds date-closed $AX5 no-notes-page/dawnwalker - 0; ds nosource-closed $AX5 no-notes-page/dawnwalker/nosource - 0
  ds date-book $AX5 no-notes-page/dawnwalker book 0; ds nosource-book $AX5 no-notes-page/dawnwalker/nosource book 0
  ds date-std $L no-notes-page/dawnwalker - 0; ds nosource-std $L no-notes-page/dawnwalker/nosource - 0
  ds game $AX5 gamepage/dawnwalker - 3; ds break $AX5 comeback/wukong/drifted - 4; ds game-book $AX5 gamepage/dawnwalker book 1; ds plus $AX5 plus/plate - 2; ds plus-std $L plus/plate - 0; ds upcoming $AX5 library/upcoming - 2
  [ "$s" = dateset ] || [ "$s" = dateset-news ] && { launch -qaRoute demo -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 5
    sim-use tap -x 418 -y 573 --device "$UDID" >/dev/null 2>&1; sleep 8; snap dateset news; for q in 1 2 3; do sim-use swipe --from 8,540 --to 8,240 --duration 2 --device "$UDID" >/dev/null 2>&1; sleep 2; snap dateset "news-s$q"; done; } ;;
offerback) # Quinn, bug-280 / #1183: with the offer and the pill showing, fold in, back to Closed, in again, then open the pill. Every step must list the screen and answer.
  ob() { local pid=$(pgrep -x Playscribe | head -1); echo "offerback $v $1: outline $(sim-use ui --device "$UDID" 2>/dev/null | grep -c '@') lines; cpu $(ps -o %cpu=,time= -p "${pid:-1}")"; snap offerback "$v-$1"; }
  for v in ax5-tabletop ax5-book ax1-tabletop std-book; do z=$AX5; case $v in ax1*) z=UICTContentSizeCategoryAccessibilityM;; std*) z=UICTContentSizeCategoryL;; esac
    a=90; o=portrait; case $v in *book) a=120; o=landscape-left;; esac
    launch -qaRoute add-game-offer/dawnwalker/pill -UIPreferredContentSizeCategoryName $z; sleep 5; ob 0-closed
    fold $a $o || { echo "offerback $v: FOLD FAILED"; continue; }; sleep 12; ob 1-in
    fold 0 portrait || { echo "offerback $v: FOLD BACK FAILED"; continue; }; sleep 12; ob 2-back
    fold $a $o || { echo "offerback $v: FOLD FAILED"; continue; }; sleep 12; ob 3-in-again
    sim-use tap --id newOnPS5Pill --device "$UDID" 2>&1 | tail -1; sleep 5; ob 4-pill-opened; ll "offerback $v"; done ;;
offerstack) # Quinn, #1183: run 52850985723 froze on the SECOND fold into Tabletop at AX5 (offer and pill showing). Three tries, with a stack whenever the screen list is empty.
  for n in 1 2 3; do launch -qaRoute add-game-offer/dawnwalker/pill -UIPreferredContentSizeCategoryName $AX5; sleep 5
    for k in 1 2; do fold 90 portrait || { echo "offerstack $n: FOLD FAILED"; continue 2; }; sleep 12; pid=$(pgrep -x Playscribe | head -1)
      lines=$(sim-use ui --device "$UDID" 2>/dev/null | grep -c '@'); echo "offerstack $n in-$k: outline $lines lines; cpu $(ps -o %cpu=,time= -p "${pid:-1}")"
      if [ "$lines" -lt 5 ]; then sample "$pid" 3 -file "$OUT/offerstack-$n-in-$k-sample.txt" >/dev/null 2>&1; snap offerstack "$n-in-$k"; ll "offerstack $n in-$k"; continue 2; fi
      snap offerstack "$n-in-$k"
      [ $k = 1 ] && { fold 0 portrait || { echo "offerstack $n: FOLD BACK FAILED"; continue 2; }; sleep 12; }; done; done ;;
toastshot) # Iris, #1183: a game page with the "Added ... Undo" toast UP. It lasts 8 s and one picture takes up to 20 s on a busy runner, so film the launch. Then Undo on the held Removed toast.
  for v in ax5-closed ax1-closed; do z=$AX5; case $v in ax1*) z=UICTContentSizeCategoryAccessibilityM;; esac
    a="-qaRoute no-notes-page/dawnwalker -qaAppearance light -qaOrientation portrait -UIPreferredContentSizeCategoryName $z"
    launch $a; xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; sleep 2; f=/tmp/toast-$v.mov; rm -f $f
    xcrun simctl io "$UDID" recordVideo --display=1 --codec h264 --force $f >/dev/null 2>&1 & rp=$!; sleep 4
    xcrun simctl launch "$UDID" $B $a >/dev/null; sleep 35; kill -INT $rp; wait $rp 2>/dev/null; cp $f "$OUT/$SHA-toastshot-$v.mov"; echo "toastshot $v: film $(wc -c < $f) bytes"; done
  launch -qaRoute quick/undo/hold -UIPreferredContentSizeCategoryName $AX5; snap toastshot undo-1-before
  echo "toastshot undo: before $(sim-use ui --device "$UDID" 2>/dev/null | grep -c Undo) ; tap $(sim-use tap --label Undo --device "$UDID" 2>&1 | tail -1 | cut -c1-140)"; sleep 5
  echo "toastshot undo: after $(sim-use ui --device "$UDID" 2>/dev/null | grep -c Undo)"; snap toastshot undo-2-after ;;
fitrows) # Quinn, #1192 (bug-285): the two rows newsfit never reached: a Gallery video title and a break page headline, at the largest text in Closed; the video rows at standard too.
  down() { sim-use swipe --from 8,560 --to 8,160 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 2; }
  for v in ax5 std; do z=$AX5; [ $v = std ] && z=UICTContentSizeCategoryL
    launch -qaRoute gamepage/gta-vi/gallery -qaAppearance light -UIPreferredContentSizeCategoryName $z; sleep 10; snap fitrows "gtavi-$v-0"; down; snap fitrows "gtavi-$v-1"; done
  launch -qaRoute gamepage/dawnwalker/gallery -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 6; for q in 1 2 3 4 5 6; do down; done; snap fitrows dawnwalker-end
  launch -qaRoute comeback/dawnwalker/other/mixed -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 5
  for q in 1 2 3 4 5; do sim-use ui --device "$UDID" 2>/dev/null | grep -i 'bring\|likely on PS5' | cut -c1-200 | sed "s/^/fitrows break-$q: /"; down; snap fitrows "break-$q"; done ;;
newsfit) # Quinn, #1192 (bug-285): no word split in the News lead, rows, a break headline, a video title and a search result, at the largest text. The lead's label is logged: it needs a long word.
  nf() { sim-use ui --device "$UDID" 2>/dev/null | grep -E 'newsLead' | cut -c1-200 | sed "s/^/newsfit $1: /"; }
  AX3=UICTContentSizeCategoryAccessibilityXL
  launch -qaRoute news -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 8; snap newsfit closed; nf closed
  for q in 1 2 3 4; do sim-use swipe --from 8,540 --to 8,240 --duration 2 --device "$UDID" >/dev/null 2>&1; sleep 2; snap newsfit "closed-s$q"; done
  launch -qaRoute news -qaAppearance light -UIPreferredContentSizeCategoryName $AX3; sleep 8; snap newsfit closed-ax3; nf closed-ax3
  launch -qaRoute news -qaAppearance light -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 8; snap newsfit closed-std
  launch -qaRoute news -qaAppearance light -qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5; sleep 8; snap newsfit landscape; nf landscape
  launch -qaRoute comeback/dawnwalker/bug/major -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 5
  for q in 1 2 3; do sim-use swipe --from 8,540 --to 8,240 --duration 2 --device "$UDID" >/dev/null 2>&1; sleep 2; snap newsfit "break-s$q"; done
  launch -qaRoute gamepage/dawnwalker/gallery -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 8
  for q in 1 2; do sim-use swipe --from 8,540 --to 8,240 --duration 2 --device "$UDID" >/dev/null 2>&1; sleep 2; snap newsfit "gallery-s$q"; done
  launch -qaRoute search -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 3; snap newsfit search-0
  f=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E ' (TextField|SearchField) ' | head -1 | grep -oE '\([0-9]+,[0-9]+ [0-9]+x[0-9]+\)' | tail -1 | tr '(),x' '    '); set -- $f
  [ $# = 4 ] && sim-use tap -x $(($1+$3/2)) -y $(($2+$4/2)) --device "$UDID" >/dev/null 2>&1; sleep 3; sim-use type "dawnwalker" --device "$UDID" >/dev/null 2>&1; sleep 5; snap newsfit search-1
  for v in book:120:landscape-left openl:180:landscape-left openp:180:portrait tabletop:90:portrait; do IFS=: read -r n d o <<<"$v"
    launch -qaRoute news -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 5; fold "$d" "$o" || { echo "newsfit $n: FOLD FAILED"; continue; }; sleep 8; snap newsfit "$n"; nf "$n"; done ;;
clockdark) # Iris on #1193 (bug-286): the clock must not turn black over dark art. Light, several cards, largest text: Closed upright at the top and after a swipe to the second card (white), Tabletop at the top and Book with the card cut by the top edge (as on main).
  tone() { xcrun simctl spawn "$UDID" log show --info --start "$t0" --style compact --predicate 'category == "tone"' 2>/dev/null | tail -1 | sed 's/.*tone: //' | cut -c1-600; }
  t0=$(date '+%Y-%m-%d %H:%M:%S'); launch -qaRoute ${CLOCK_ROUTE:-many-updates} -qaAppearance light -qaToneLog YES -qaOrientation portrait -UIPreferredContentSizeCategoryName $AX5; sleep 4; snap clockdark closed-0; echo "clockdark closed-0: $(tone)"
  sim-use swipe --from 340,280 --to 40,280 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 3; snap clockdark closed-second; echo "clockdark closed-second: $(tone)"
  t0=$(date '+%Y-%m-%d %H:%M:%S'); launch -qaRoute ${CLOCK_ROUTE:-many-updates} -qaAppearance light -qaToneLog YES -UIPreferredContentSizeCategoryName $AX5; sleep 4
  if fold 120 landscape-left; then sleep 6; snap clockdark book-0; echo "clockdark book-0: $(tone)"; cut=0
    for q in 1 2 3 4 5 6 7 8 9; do sim-use swipe --from 6,520 --to 6,440 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 2; l=$(tone); echo "clockdark book-$q: $l"
      read -r top bot <<<"$(grep -oE 'hero:x-?[0-9]+\.\.[0-9]+ y-?[0-9]+\.\.-?[0-9]+' <<<"$l" | head -1 | sed -E 's/.* y(-?[0-9]+)\.\.(-?[0-9]+)/\1 \2/')"
      if [ -n "${top:-}" ] && [ "$top" -lt 0 ] && [ "$bot" -gt 40 ]; then snap clockdark book-cut; cut=1; break; fi; done; [ $cut = 1 ] || snap clockdark book-end
    echo "clockdark book: cut position reached: $cut"
  else echo "clockdark book: FOLD FAILED"; fi
  t0=$(date '+%Y-%m-%d %H:%M:%S'); launch -qaRoute ${CLOCK_ROUTE:-many-updates} -qaAppearance light -qaToneLog YES -UIPreferredContentSizeCategoryName $AX5; sleep 4
  if fold 120 portrait; then sleep 6; snap clockdark tabletop-0; echo "clockdark tabletop-0: $(tone)"; else echo "clockdark tabletop: FOLD FAILED"; fi ;;
final081) # Quinn, 0.8.1 final check on main: the break page's words for a stuck break, new content on a break page (live feed), and the alerts card in Open portrait at the largest text.
  for g in dawnwalker/stuck elden-ring/waiting/yearormore; do n=${g%%/*}
    launch -qaRoute comeback/$g -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 20; snap final081 "$n-0"
    sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'balance|new content|since your break|expansion|DLC' | cut -c1-200 | sed "s/^/final081 $n: /"
    for q in 1 2; do sim-use swipe --from 6,560 --to 6,240 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 2; snap final081 "$n-$q"; done; done
  launch -qaRoute demo -UIPreferredContentSizeCategoryName $AX5; sleep 7
  if fold 180 portrait; then sleep 12; snap final081 openp-0; for q in 1 2 3 4; do sim-use swipe --from 6,760 --to 6,460 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 2; snap final081 "openp-$q"; done
  else echo "final081 openp: FOLD FAILED"; fi ;;
breaklines) # Quinn, bug-295 and bug-296: the lines under the name on a break page, on real games from the live feed. Dawnwalker (bundled), Fortnite (igdb 1905, no notes readable) and Elden Ring (119133, a real content launch): the index games are added the real way first, then a second launch opens their break page. Closed; standard, then Dawnwalker stuck and Fortnite at the largest text.
  L=UICTContentSizeCategoryL
  one() { launch -qaRoute "comeback/$2" -UIPreferredContentSizeCategoryName "$3"; sleep 20; snap breaklines "$1-0"
    sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'since your break|update lists|updates list|sorted|patch notes|new content|difficulty|You (got|took|were)|expansion|DLC' | cut -c1-240 | sed "s/^/breaklines $1: /"
    for q in $(seq 1 "$4"); do sim-use swipe --from 6,560 --to 6,240 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 2; snap breaklines "$1-$q"; done; }
  one dawn-stuck dawnwalker/stuck $L 1; one dawn-bug dawnwalker/bug $L 1; one dawn-stuck-ax5 dawnwalker/stuck $AX5 2
  launch -qaRoute add-via-search/119133 -UIPreferredContentSizeCategoryName $L; sleep 25; snap breaklines elden-added
  one elden-waiting igdb-119133/waiting/yearormore $L 2; one elden-stuck igdb-119133/stuck/yearormore $L 1
  launch -qaRoute add-via-search/1905 -UIPreferredContentSizeCategoryName $L; sleep 25; snap breaklines fortnite-added
  sim-use tap --label "Companion" --device "$UDID" >/dev/null 2>&1; sleep 4; snap breaklines fortnite-companion; echo "breaklines fortnite-companion: $(sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'time to beat|at a glance|Modes' | cut -c1-160 | tr '\n' ';')" # bug-300: no Time to beat row, no gap
  one fortnite-bug igdb-1905/bug $L 1; one fortnite-stuck igdb-1905/stuck $L 0; one fortnite-bug-ax5 igdb-1905/bug $AX5 1 ;;
year81) # Quinn, #1209 (bug-305): December 2026 dates keep their day in January 2027. Outer cover; Library in Closed (update card, then tiles) at the usual and largest size; Library in Book and Open; an older game's tile. Every date the outline holds is printed.
  L=UICTContentSizeCategoryL
  dt() { sim-use ui --device "$UDID" 2>/dev/null | grep -E '(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)' | cut -c1-200 | head -14 | sed "s/^/year81 $1: /"; }
  launch -qaRoute cover -UIPreferredContentSizeCategoryName $L; sleep 6; snap year81 cover-std; dt cover-std
  launch -qaRoute cover -UIPreferredContentSizeCategoryName $AX5; sleep 6; snap year81 cover-ax5; dt cover-ax5
  for z in std:$L ax5:$AX5; do n=${z%%:*}
    launch -qaRoute many-updates -UIPreferredContentSizeCategoryName ${z#*:}; sleep 6; snap year81 "closed-$n-0"; dt "closed-$n-0"
    for q in 1 2 3; do sim-use swipe --from 233,560 --to 233,280 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap year81 "closed-$n-$q"; dt "closed-$n-$q"; done; done
  launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $L; fold 120 landscape-left || { echo "year81 book: FOLD FAILED"; continue; }; sleep 10; snap year81 book-std; dt book-std
  launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $L; fold 180 landscape-left || { echo "year81 open: FOLD FAILED"; continue; }; sleep 12; snap year81 open-std; dt open-std ;;
uptap) # Quinn, bug-321 (Nadia, Theo): Upcoming tiles are listed far taller than they are drawn. Real taps on a tile that sits under a tall listed frame: which game opens? Closed, usual size, 0.8.1. Points: middle of the cover, its left edge, the start of its name, the gap above it, and the middle of the frame listed for the tile above.
  launch -qaRoute library/upcoming -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 25
  for k in 1 2 3 4 5 6 7 8; do sim-use swipe --from 233,560 --to 233,330 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 3; sim-use ui --device "$UDID" > /tmp/ut.txt 2>/dev/null
    pick=$(python3 - <<'PY'
import re
t=[]
for l in open('/tmp/ut.txt'):
    m=re.search(r'Button\s+"([^"]*, Out [^"]*)".*?\((-?[\d.]+),(-?[\d.]+) ([\d.]+)x([\d.]+)\)',l)
    if m: t.append((m[1],*[float(v) for v in m.groups()[1:]]))
best=None
for a in t:
    for b in t:
        if a[1]==b[1] and 190<b[2]-a[2]<300 and a[4]>=400 and a[2]>40 and b[2]+185<630 and b[2]<a[2]+a[4]-150:
            best=best or (a,b)
if best:
    a,b=best; print('|'.join([a[0],b[0]]+[str(int(v)) for v in (a[1],a[2],a[4],b[2])]))
PY
)
    [ -n "$pick" ] && break; done
  echo "uptap pick (above|below|x|y above|listed height above|y below): ${pick:-NONE}"; snap uptap 0-list; [ -n "$pick" ] || continue
  IFS='|' read -r an bn tx ay ah by <<<"$pick"
  ut() { sim-use tap -x "$2" -y "$3" --device "$UDID" >/dev/null 2>&1; sleep 5; snap uptap "$1"; sim-use ui --device "$UDID" > /tmp/ut2.txt 2>/dev/null
    echo "uptap $1 at $2,$3: $(grep -E 'Heading|#gameBack' /tmp/ut2.txt | cut -c1-110 | head -4 | tr '\n' ';')"
    if grep -q '#gameBack' /tmp/ut2.txt; then local fr; fr=$(grep '#gameBack' /tmp/ut2.txt | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | head -1 | tr '()x,' '    ' | awk '{printf "%d %d",$1+$3/2,$2+$4/2}'); sim-use tap -x "${fr% *}" -y "${fr#* }" --device "$UDID" >/dev/null 2>&1; sleep 4; fi
    echo "uptap after $1, tile below is listed: $(sim-use ui --device "$UDID" 2>/dev/null | grep -F "${bn:0:20}" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | head -1)"; }
  ut 1-cover-middle $((tx+53)) $((by+70)); ut 2-cover-left-edge $((tx+4)) $((by+70)); ut 3-name-start $((tx+5)) $((by+156))
  ut 4-gap-above $((tx+5)) $((by-6)); ut 5-listed-middle-of-tile-above $((tx+53)) $((ay+ah/2)) ;;
fit82book) # Quinn, #1204: the Library in Book with many updates, largest text.
  launch -qaRoute many-updates -UIPreferredContentSizeCategoryName $AX5; fold 120 landscape-left || { echo "fit82book: FOLD FAILED"; continue; }; sleep 8; snap fit82book ax5 ;;
bug82b) # Quinn, #1229 again at its next head: bug-330 (the feed's typed notes win for Dawnwalker 1.1, its story lines stay hidden), five fixes lead and each update shows its own, no empty New group, Valhalla at the usual size (its first launch only loads the history), the game page's "In the last year" row after Back.
  bq() { : > /tmp/bp.txt; launch -qaRoute "$2" -UIPreferredContentSizeCategoryName "$3"; sleep "$5"; snap bug82b "$1-00"; sim-use ui --device "$UDID" 2>/dev/null >> /tmp/bp.txt
    for q in $(seq -w 1 "$4"); do sim-use swipe --from 200,530 --to 200,200 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 2; snap bug82b "$1-$q"; sim-use ui --device "$UDID" 2>/dev/null >> /tmp/bp.txt; done
    grep -oE '(StaticText|Heading|Button) +"[^"]*"' /tmp/bp.txt | awk '!s[$0]++' | cut -c1-260 | sed "s/^/bug82b $1: /"; }
  L=UICTContentSizeCategoryL; launch -qaRoute comeback/133004/bug -UIPreferredContentSizeCategoryName $L; sleep 45; bq valhalla-std comeback/133004/bug $L 03 25
  bq dawn-std comeback/dawnwalker/bug $L 05 25; bq dawn-ax5 comeback/dawnwalker/bug $AX5 20 25
  for z in std:$L ax5:$AX5; do IFS=: read -r n c <<<"$z"; launch -qaRoute comeback/dawnwalker/bug/yearormore -UIPreferredContentSizeCategoryName "$c"; sleep 20; snap bug82b "year-$n"
    r=$(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 -E 'Button +"Back to'); echo "bug82b back $n: ${r:-NOT LISTED}"
    read -r x y <<<"$(echo "$r" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}')"
    [ -z "$y" ] || sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 5
    for q in 0 1 2; do snap bug82b "row-$n-$q"; sim-use ui --device "$UDID" 2>/dev/null | grep -E "In the last year|Since your break" | sed "s/^/bug82b row $n-$q: /"; sim-use swipe --from 200,530 --to 200,270 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 2; done; done
  bq page-std release/dawnwalker/dawnwalker@1.1 $L 12 20 ;;
bug82) # Quinn, #1229 (bug-313, bug-316; Iris's bar): a break for a bug, Closed, usual then largest text, each page read from the top to its end, every listed line printed once. Then Back to the game page and its "In the last year" row. Valhalla (133004) needs the live feed.
  bp() { : > /tmp/bp.txt; launch -qaRoute "comeback/$2" -UIPreferredContentSizeCategoryName "$3"; sleep "$5"; snap bug82 "$1-0"; sim-use ui --device "$UDID" 2>/dev/null >> /tmp/bp.txt
    for q in $(seq 1 "$4"); do sim-use swipe --from 200,530 --to 200,200 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 2; snap bug82 "$1-$q"; sim-use ui --device "$UDID" 2>/dev/null >> /tmp/bp.txt; done
    grep -oE '(StaticText|Heading|Button) +"[^"]*"' /tmp/bp.txt | awk '!s[$0]++' | cut -c1-260 | sed "s/^/bug82 $1: /"; }
  for z in std:UICTContentSizeCategoryL:6 ax5:$AX5:12; do IFS=: read -r n c k <<<"$z"
    bp "valhalla-$n" 133004/bug "$c" "$k" 45; bp "dawn-$n" dawnwalker/bug "$c" "$k" 25; bp "year-$n" dawnwalker/bug/yearormore "$c" "$k" 25
    bp "yearrow-$n" dawnwalker/bug/yearormore "$c" 0 20; r=$(sim-use ui --device "$UDID" 2>/dev/null | grep -m1 '#BackButton'); echo "bug82 back: ${r:-NOT LISTED}"
    read -r x y <<<"$(echo "$r" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}')"
    [ -z "$y" ] || sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 4; snap bug82 "gamepage-$n-0"
    for q in 1 2 3; do sim-use ui --device "$UDID" 2>/dev/null | grep -E "In the last year|Since your break" | sed "s/^/bug82 row $n-$((q-1)): /"; sim-use swipe --from 200,530 --to 200,270 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 2; snap bug82 "gamepage-$n-$q"; done; done
  bp silksong-std silksong/bug/yearormore UICTContentSizeCategoryL 2 25 ;;
domedead|domedead-tab|domedead-out|domedead-out-tab) # -out: as the outside-player build (PlayscribeOuterCover = NO in Info.plist, what release.yml's outside_build sets), so no outer cover notice.
  # Quinn (Nadia, main fault 5, Sat 2 Jan): the other way in. REAL first run (fresh install, no -qaRoute), largest text, Dome Keeper by search as the only game: it has no update to open, so the Library's own offer "Know when your games update on PS5" must be whole on the first screen with no scroll. A still of each card, then the Library before anything is swiped; -tab folds to Tabletop there. Then a swipe at a time until the offer is whole.
  app=$(xcrun simctl get_app_container "$UDID" $B app); rm -rf /tmp/domedead; mkdir -p /tmp/domedead; cp -R "$app" /tmp/domedead/App.app
  case "$s" in *-out*) /usr/libexec/PlistBuddy -c "Set :PlayscribeOuterCover NO" /tmp/domedead/App.app/Info.plist && codesign -f -s - /tmp/domedead/App.app >/dev/null 2>&1; echo "$s: PlayscribeOuterCover = $(/usr/libexec/PlistBuddy -c 'Print :PlayscribeOuterCover' /tmp/domedead/App.app/Info.plist)" ;; esac
  xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; xcrun simctl uninstall "$UDID" $B; xcrun simctl install "$UDID" /tmp/domedead/App.app || { echo "$s: REINSTALL FAILED"; continue; }
  ddline() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1; }
  ddtap() { # $1 = egrep on the outline line, $2 = how many 2 s waits
    local k ln x y; for k in $(seq 1 "${2:-15}"); do ln=$(ddline "$1"); [ -n "$ln" ] && break; sleep 2; done; echo "$s tap $1: ${ln:-NOT LISTED}" | cut -c1-200; [ -n "$ln" ] || return 1
    read -r x y <<<"$(echo "$ln" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}')"; sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; }
  ddout() { sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText|Group' | cut -c1-170 | head -45 | sed "s/^/$s $1: /"; }
  launch -UIPreferredContentSizeCategoryName $AX5; ddtap 'Button +"Take the tour"' || { ddout welcome; continue; }; sleep 5
  ddtap '#tourPickSearch' || { ddout pick; continue; }; sleep 3; sim-use type "dome keeper" --device "$UDID" >/dev/null 2>&1; sleep 8; snap "$s" 1-searched; ddout searched
  ddtap 'Button +"Dome Keeper' 10 || continue; sleep 3; snap "$s" 2-picked; ddtap '#tourPickAdd' || { ddout picked; continue; }; sleep 8
  for k in 1 2 3 4; do snap "$s" "3-card-$k"; ddout "card-$k"; ddline '#tourTipGotIt' | grep -q . && { echo "$s: it has an update after all, so this run proves nothing about the Library card"; break; }
    ddtap 'Button +"(Next|Done)"' 3 || break; sleep 3; done
  # Run 53167651697: a real first run shows the outer cover notice next, and it covered the Library to the end. Answer it ("Not now" is below its first screen here), then look.
  sleep 3; echo "$s: cards answered $(date -u +%H:%M:%SZ)"; snap "$s" 3-notice
  # Listed is not enough: in 53175893740 it was listed at y 669, below the 678 edge, and the tap hit nothing. Swipe until its bottom is above 640.
  if [[ "$s" == *-out* ]]; then ddline '#outerNotice|Before you turn on' | grep -q . && echo "$s: NOTICE SHOWN IN THE OUTSIDE BUILD"; else
  for k in $(seq 1 12); do ddline '#outerNoticeNotNow' | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{exit !($2+$4<640)}' && ddline '#outerNoticeNotNow' | grep -q . && break; sim-use swipe --from 180,480 --to 180,180 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; done
  sleep 2; snap "$s" 3-notice-end; ddtap '#outerNoticeNotNow' 2; sleep 5; fi
  ddline '#outerNotice|Before you turn on' | grep -q . && { echo "$s: NOTICE STILL UP"; ddout notice; continue; }; snap "$s" 4-library-first; ddout library
  if [[ "$s" == *-tab ]]; then fold 90 portrait || { echo "$s: FOLD FAILED"; continue; }; sleep 8; snap "$s" 5-tabletop-first; ddout tabletop
    ddline '#poseTipButton' | grep -q . && { ddtap '#poseTipButton' 2; sleep 3; snap "$s" 5-tabletop-tip-answered; ddout tabletop-answered; }; fi
  for q in 1 2 3; do y0=580; y1=420; [[ "$s" == *-tab ]] && { y0=640; y1=480; }; sim-use swipe --from 200,$y0 --to 200,$y1 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 2; snap "$s" "6-swipe-$q"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Know when|Turn on alerts|"Not now"|alertsOffer' | sed "s/^/$s swipe-$q: /"; done
  # bug-325 (Jun, Nadia): in Closed the offer lies over the search field and the Latest updates pager, which the list still lists. Does a tap on the card's own words reach what is under it?
  [ "$s" = domedead-out-tab ] && { launch -UIPreferredContentSizeCategoryName $AX5; sleep 10; snap "$s" 7-closed-before-tap; ddout before-tap; for p in "200 405" "200 482" "355 520"; do read -r x y <<<"$p"; sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 3; snap "$s" "7-tap-$y"; echo "$s tap $p: $(ddline '#alertsOffer|Know when' | cut -c1-120) | keyboard: $(ddline '#Search|#shift' | cut -c1-60)"; done; } ;;
br324) # Quinn, #1243 (bug-324, bug-344) at 7488e412. Real games first: No Man's Sky's and Dawnwalker's break pages over a year, Elden Ring 1.17.2. Then the invented update: notes not held (Closed, Tabletop) and the plain four-day-old line. The publisher's link is measured, never tapped (bug-343).
  L=UICTContentSizeCategoryL
  bt() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "#noPatchNotes|known only|seen on PC only|have the patch notes|No patch notes|Link|page on|Official news|#sourceLink|in the last year|in this count" | cut -c1-260 | sed "s/^/br324 $1: /"; }
  bc() { launch -qaRoute "$2" -UIPreferredContentSizeCategoryName "$3"; sleep "$5"; snap br324 "$1-0"; bt "$1-0"; local q; for q in $(seq 1 "$4"); do sim-use swipe --from 200,530 --to 200,230 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 2; snap br324 "$1-$q"; bt "$1-$q"; done; }
  launch -qaRoute comeback/no-mans-sky/yearormore -UIPreferredContentSizeCategoryName $L; sleep 40
  bc nms-std comeback/no-mans-sky/yearormore $L 2 20; bc nms-ax5 comeback/no-mans-sky/yearormore $AX5 4 20
  bc dawn-std comeback/dawnwalker/yearormore $L 1 20; bc dawn-ax5 comeback/dawnwalker/yearormore $AX5 4 15
  launch -qaRoute add-via-search/119133 -UIPreferredContentSizeCategoryName $L; sleep 30; snap br324 elden-std; bt elden-std
  bc held-std no-notes-update/dawnwalker/not-held $L 1 8; bc held-ax5 no-notes-update/dawnwalker/not-held $AX5 3 8
  bc old-std no-notes-update/dawnwalker/old $L 0 8; bc old-ax5 no-notes-update/dawnwalker/old $AX5 2 8
  for z in std:$L ax5:$AX5; do launch -qaRoute no-notes-update/dawnwalker/not-held -UIPreferredContentSizeCategoryName "${z#*:}"; sleep 6; fold 90 portrait; sleep 8; snap br324 "tabletop-${z%%:*}-0"; bt "tabletop-${z%%:*}-0"
    sim-use swipe --from 200,880 --to 200,620 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 2; snap br324 "tabletop-${z%%:*}-1"; bt "tabletop-${z%%:*}-1"; done ;;
stuck82c) # Quinn, #1220 at e1011992, on top of #1229: real games first (a simulated update stays for later launches). Control Resonant is launched twice, because its first launch only loads the history; each page from its top, a still at every swipe.
  sr() { : > /tmp/sp.txt; launch -qaRoute "comeback/$2" -UIPreferredContentSizeCategoryName "$3"; sleep "$5"; snap stuck82c "$1-00"; sim-use ui --device "$UDID" 2>/dev/null >> /tmp/sp.txt
    for q in $(seq -w 1 "$4"); do sim-use swipe --from 200,530 --to 200,200 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 2; snap stuck82c "$1-$q"; sim-use ui --device "$UDID" 2>/dev/null >> /tmp/sp.txt; done
    grep -oE '(StaticText|Heading|Button) +"[^"]*"' /tmp/sp.txt | awk '!s[$0]++' | cut -c1-240 | sed "s/^/stuck82c $1: /"; }
  L=UICTContentSizeCategoryL; launch -qaRoute comeback/control-resonant/stuck -UIPreferredContentSizeCategoryName $L; sleep 40
  sr control-std control-resonant/stuck $L 04 20; sr dawn-std dawnwalker/stuck/yearormore $L 06 20
  sr control-ax5 control-resonant/stuck $AX5 14 20; sr dawn-ax5 dawnwalker/stuck/yearormore $AX5 22 20
  sr invented-std dawnwalker/stuck/difficulty $L 03 15; sr alone-std dawnwalker/stuck/difficulty/alone $L 03 15; sr alone-ax5 dawnwalker/stuck/difficulty/alone $AX5 08 15 ;;
stuck82b) # Quinn, #1220 again: in run 53163085752 the usual-size swipes began on the pinned buttons, so nothing scrolled, and the simulated update from the invented route stayed in Dawnwalker. Real games only, before any simulated one, swipes from y 530 (above the buttons).
  sq() { : > /tmp/sp.txt; launch -qaRoute "comeback/$2" -UIPreferredContentSizeCategoryName "$3"; sleep 20; snap stuck82b "$1-00"; sim-use ui --device "$UDID" 2>/dev/null >> /tmp/sp.txt
    for q in $(seq -w 1 "$4"); do sim-use swipe --from 200,530 --to 200,190 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 2; [ "$((10#$q))" -ge "$5" ] && snap stuck82b "$1-$q"; sim-use ui --device "$UDID" 2>/dev/null >> /tmp/sp.txt; done
    grep -oE '(StaticText|Heading|Button) +"[^"]*"' /tmp/sp.txt | awk '!s[$0]++' | cut -c1-240 | sed "s/^/stuck82b $1: /"; }
  sq control-std control-resonant/stuck UICTContentSizeCategoryL 06 1; sq dawn-std dawnwalker/stuck/yearormore UICTContentSizeCategoryL 06 1
  sq control-ax5 control-resonant/stuck $AX5 20 8; sq dawn-ax5 dawnwalker/stuck/yearormore $AX5 22 4
  sq invented-std dawnwalker/stuck/difficulty UICTContentSizeCategoryL 04 1; sq alone-std dawnwalker/stuck/difficulty/alone UICTContentSizeCategoryL 03 1 ;;
stuck82) # Quinn, #1220 (s-082, Iris's bar): a stuck break's page, Closed, usual then largest text, read from the top to its end. Invented line (difficulty, and alone), Control Resonant 1.5 (two lines lead), Dawnwalker 1.1 and 1.2 over a year. Every line the outline lists is printed once per page, to look for repeats.
  sp() { : > /tmp/sp.txt; launch -qaRoute "comeback/$2" -UIPreferredContentSizeCategoryName "$3"; sleep 20; snap stuck82 "$1-0"; sim-use ui --device "$UDID" 2>/dev/null >> /tmp/sp.txt
    for q in $(seq 1 "$4"); do sim-use swipe --from 200,580 --to 200,240 --duration 0.9 --device "$UDID" >/dev/null 2>&1; sleep 2; snap stuck82 "$1-$q"; sim-use ui --device "$UDID" 2>/dev/null >> /tmp/sp.txt; done
    grep -oE '(StaticText|Heading|Button) +"[^"]*"' /tmp/sp.txt | awk '!s[$0]++' | cut -c1-240 | sed "s/^/stuck82 $1: /"; }
  for z in std:UICTContentSizeCategoryL:4 ax5:$AX5:9; do IFS=: read -r n c k <<<"$z"
    sp "invented-$n" dawnwalker/stuck/difficulty "$c" "$k"; sp "alone-$n" dawnwalker/stuck/difficulty/alone "$c" "$((k/2))"
    sp "control-$n" control-resonant/stuck "$c" "$k"; sp "dawn-$n" dawnwalker/stuck/yearormore "$c" "$k"; done ;;
fit82c) # Quinn, #1204 at daf7bff1 (Iris, bar 1): an open Known Issues group with its Follow buttons in BOOK at the largest text. Arc Raiders 2.12.0, then Darktide 1.14.3.
  bk() { # bk <route> <name>: launch, fold to Book, scroll the right page (then the left) until the group is on screen, open it, stills down it
    local r x y sx k; launch -qaRoute "$1" -UIPreferredContentSizeCategoryName $AX5; sleep 12; fold 120 landscape-left || { echo "fit82c $2: FOLD FAILED"; return; }; sleep 10; snap fit82c "$2-top"
    for sx in 720 220; do y=""; for k in $(seq 1 14); do r=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button +"Known Issues' | head -1); x=""; y=""
        read -r x y <<<"$(echo "$r" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}')"
        [ -n "$y" ] && [ "$y" -gt 90 ] && [ "$y" -lt 420 ] && break; y=""; sim-use swipe --from $sx,520 --to $sx,320 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; done; [ -n "$y" ] && break; done
    echo "fit82c $2: ${r:-NOT LISTED} at ${y:-NOT TAPPED}" | cut -c1-200; [ -z "$y" ] || echo "$r" | grep -q Expanded || sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 3; snap fit82c "$2-0"
    for k in 1 2 3; do sim-use swipe --from $sx,540 --to $sx,260 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap fit82c "$2-$k"; done
    sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'follow' | cut -c1-200 | sed "s/^/fit82c $2: /"; }
  bk release/arc-raiders/arc-raiders@2.12.0 arc
  launch -qaRoute add-via-search/135998/library -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 25
  bk release/igdb-135998/warhammer-40-000-darktide-135998@1.14.3 darktide ;;
fit82b|fit82bx) # fit82bx: without the Book part. Quinn, #1204: what fit82 did not reach at the largest text: the break page's "What these updates bring" list to its end, Update 1.1's open "General" group (far down), and the break page in Book.
  launch -qaRoute comeback/dawnwalker/bug -UIPreferredContentSizeCategoryName $AX5; sleep 10
  for q in $(seq 1 16); do sim-use swipe --from 200,620 --to 200,180 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; [ "$q" -ge 4 ] && snap fit82b "brings-$q"; done
  launch -qaRoute release/dawnwalker/dawnwalker@1.1 -UIPreferredContentSizeCategoryName $AX5; sleep 6; y=""
  for q in $(seq 1 30); do r=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button +"General,' | head -1); x=""; y=""
    read -r x y <<<"$(echo "$r" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}')"
    [ -n "$y" ] && [ "$y" -gt 70 ] && [ "$y" -lt 560 ] && break; y=""; sim-use swipe --from 200,560 --to 200,260 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; done
  echo "fit82b general: ${r:-NOT LISTED} at ${y:-NOT TAPPED}" | cut -c1-200; [ -z "$y" ] || sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 3; snap fit82b general-0
  for q in 1 2 3 4 5; do sim-use swipe --from 200,600 --to 200,200 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap fit82b "general-$q"; done
  [ "$s" = fit82bx ] && continue
  launch -qaRoute comeback/dawnwalker/bug -UIPreferredContentSizeCategoryName $AX5; fold 120 landscape-left || { echo "fit82b book: FOLD FAILED"; continue; }; sleep 10; snap fit82b book-0
  for q in 1 2 3 4; do sim-use swipe --from 720,560 --to 720,200 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sim-use swipe --from 220,560 --to 220,200 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap fit82b "book-$q"; done ;;
fit82|fit82x) # fit82x: without the Book part. Quinn, #1204 (bug-289, bug-291): change lines keep words whole. Closed at the largest text: Dawnwalker's break page; Update 1.1's open "General" group; Arc Raiders' Known Issues with Follow buttons; Darktide's mixed group. Then usual size for the same update and the Follow row, and the Library in Book with many updates.
  L=UICTContentSizeCategoryL
  pg() { for q in $(seq 1 "$2"); do sim-use swipe --from 233,560 --to 233,260 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap fit82 "$1-$q"; done; }
  grp() { # grp <pattern> <name>: scroll until the group's button is on screen, tap it, still
    local r x y k; y=""; for k in 1 2 3 4 5 6 7 8 9 10 11 12; do r=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E "Button +\"$1" | head -1); x=""; y=""
      read -r x y <<<"$(echo "$r" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}')"
      [ -n "$y" ] && [ "$y" -gt 70 ] && [ "$y" -lt 520 ] && break; y=""; sim-use swipe --from 233,520 --to 233,300 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; done
    echo "fit82 $2: ${r:-NOT LISTED} at ${y:-NOT TAPPED}" | cut -c1-200; [ -z "$y" ] || echo "$r" | grep -q Expanded || sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 3; snap fit82 "$2-0"; }
  launch -qaRoute comeback/dawnwalker/bug -UIPreferredContentSizeCategoryName $AX5; sleep 12; snap fit82 break-ax5-0; pg break-ax5 7
  for z in ax5:$AX5 std:$L; do n=${z%%:*}; c=${z#*:}
    launch -qaRoute release/dawnwalker/dawnwalker@1.1 -UIPreferredContentSizeCategoryName $c; sleep 6; grp "General" "update-$n"; pg "update-$n" 2
    launch -qaRoute release/arc-raiders/arc-raiders@2.12.0 -UIPreferredContentSizeCategoryName $c; sleep 15; grp "Known Issues" "follow-$n"; pg "follow-$n" 2
    sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'follow' | cut -c1-200 | sed "s/^/fit82 follow-$n: /"; done
  launch -qaRoute add-via-search/135998/library -UIPreferredContentSizeCategoryName $L; sleep 25
  launch -qaRoute release/igdb-135998/warhammer-40-000-darktide-135998@1.14.3 -UIPreferredContentSizeCategoryName $AX5; sleep 15; grp "Known Issues" mixed-ax5; pg mixed-ax5 3
  [ "$s" = fit82x ] && continue
  for z in ax5:$AX5 std:$L; do n=${z%%:*}; launch -qaRoute many-updates -UIPreferredContentSizeCategoryName ${z#*:}; fold 120 landscape-left || { echo "fit82 book $n: FOLD FAILED"; continue; }; sleep 8; snap fit82 "book-$n"; done ;;
list307) # Quinn, bug-307: old dates with their year. Closed, usual then largest text. The Library's list (quick/wishlist), then two games known only to a quarter: Inzoi (tile, not out) and Dice Gambit (hero and tile). Prints every line with a date.
  dl() { sim-use ui --device "$UDID" 2>/dev/null | grep -E '(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec|Q[1-4]|Released|Expected|released|expected)' | cut -c1-200 | sed "s/^/list307 $1: /"; }
  for z in L AccessibilityXXXL; do t=UICTContentSizeCategory$z
    launch -qaRoute quick/wishlist -libraryLayout list -qaAppearance light -UIPreferredContentSizeCategoryName $t; sleep 6
    n=3; [ "$z" = L ] || n=6
    for q in $(seq 1 $n); do sim-use swipe --from 200,580 --to 200,280 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap list307 "list-$z-$q"; dl "list $z-$q"; done
    for id in 279051 211497; do
      launch -qaRoute add-via-search/$id/library -libraryLayout tiles -qaAppearance light -UIPreferredContentSizeCategoryName $t; sleep 14; snap list307 "$id-$z-0"; dl "$id $z-0"
      n=2; [ "$z" = L ] || n=4
      for q in $(seq 1 $n); do sim-use swipe --from 200,580 --to 200,280 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap list307 "$id-$z-$q"; dl "$id $z-$q"; done; done; done ;;
per308) # Quinn, #1215 (bug-308): a game whose quarter ended. Dice Gambit as hero and tile, std and largest; its page; Beyond Contact (live PS5 updates, so "Released"); the Add search row; then Dice Gambit moved to Wishlist by tap, the Upcoming tab, and its Tabletop stage.
  L=UICTContentSizeCategoryL
  pl() { sim-use ui --device "$UDID" 2>/dev/null | grep -Ei '(Q[1-4]|2022|2026|released|expected|not out|watchlist|coming|ooking for)' | cut -c1-200 | head -14 | sed "s/^/per308 $1: /"; }
  pw() { for w in $(seq 1 15); do sim-use ui --device "$UDID" 2>/dev/null | grep -qi 'looking for' || break; sleep 8; done; echo "per308 $1: waited $w"; }
  pt() { # pt <pattern>: tap the middle of the first listed button that matches
    local r x y; r=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1); x=""; y=""
    read -r x y <<<"$(echo "$r" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}')"
    echo "per308 tap $1: ${r:-NOT LISTED}" | cut -c1-200; [ -z "$y" ] || sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 3; }
  sw() { if [ $(($1 % 2)) = 1 ]; then sim-use swipe --from 200,300 --to 200,40 --duration 0.8 --device "$UDID" >/dev/null 2>&1; else sim-use swipe --from 200,580 --to 200,320 --duration 0.8 --device "$UDID" >/dev/null 2>&1; fi; sleep 2; }
  for e in 211497:std 211497:ax5 169993:std; do id=${e%%:*}; z=${e#*:}; if [ $z = ax5 ]; then t=$AX5; nx=184; ny=589; n=5; else t=$L; nx=218; ny=604; n=2; fi
    launch -qaRoute add-via-search/$id/library -libraryLayout tiles -qaAppearance light -UIPreferredContentSizeCategoryName $t; sleep 8
    sim-use tap -x $nx -y $ny --device "$UDID" >/dev/null 2>&1; sleep 2; pw "$id-$z"; snap per308 "$id-$z-0"; pl "$id-$z-0"
    for q in $(seq 1 $n); do sw $q; snap per308 "$id-$z-$q"; pl "$id-$z-$q"; done; done
  launch -qaRoute "add/picked/Dice Gambit" -UIPreferredContentSizeCategoryName $L; sleep 8; snap per308 add-row; pl add-row
  launch -qaRoute add-via-search/211497 -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 10; pw page-ax5; snap per308 page-ax5; pl page-ax5
  launch -qaRoute add-via-search/211497 -qaAppearance light -UIPreferredContentSizeCategoryName $L; sleep 10; pw page-std; snap per308 page-std; pl page-std
  sim-use tap "#rail.status" --wait-timeout 8 --device "$UDID" >/dev/null 2>&1; sleep 3; pt 'Button +"Wishlist'; snap per308 page-wishlist; pl page-wishlist
  pt 'Button +"(Back|Library)'; pt 'Button +"Upcoming'; sleep 5; snap per308 upcoming-0; pl upcoming-0
  for q in 1 2; do sw $q; snap per308 "upcoming-$q"; pl "upcoming-$q"; done
  fold 90 portrait || { echo "per308 tabletop: FOLD FAILED"; continue; }; sleep 12; snap per308 upcoming-tt; pl upcoming-tt ;;
per308b) # Quinn (#1215, and bug-312 for Mara): what per308 missed. Dice Gambit on the watchlist in the Upcoming tab, Closed then Tabletop; then Beyond Contact (its PS5 rows are only likely): Add's results, its tile and its page.
  L=UICTContentSizeCategoryL
  pb() { sim-use ui --device "$UDID" 2>/dev/null | grep -Ei '(Beyond|Dice|2022|2026|released|expected|not out|watchlist|coming|ooking for)' | cut -c1-200 | head -14 | sed "s/^/per308b $1: /"; }
  launch -qaRoute add-via-search/211497 -qaAppearance light -UIPreferredContentSizeCategoryName $L; sleep 20
  sim-use tap "#rail.status" --wait-timeout 8 --device "$UDID" >/dev/null 2>&1; sleep 3; sim-use tap -x 317 -y 301 --device "$UDID" >/dev/null 2>&1; sleep 2; sim-use tap -x 100 -y 640 --device "$UDID" >/dev/null 2>&1; sleep 3
  sim-use tap "#gameBack" --wait-timeout 8 --device "$UDID" >/dev/null 2>&1; sleep 4; snap per308b library-wishlist; pb library-wishlist
  sim-use tap "#libraryTab-upcoming" --wait-timeout 8 --device "$UDID" >/dev/null 2>&1 || sim-use tap -x 279 -y 619 --device "$UDID" >/dev/null 2>&1; sleep 6; snap per308b upcoming-0; pb upcoming-0
  for q in 1 2; do sim-use swipe --from 200,560 --to 200,320 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap per308b "upcoming-$q"; pb "upcoming-$q"; done
  launch -qaRoute "add/picked/Beyond Contact" -UIPreferredContentSizeCategoryName $L; sleep 10; snap per308b bc-add-row; pb bc-add-row
  launch -qaRoute add-via-search/169993 -UIPreferredContentSizeCategoryName $L; sleep 20; snap per308b bc-page; pb bc-page
  launch -qaRoute add-via-search/169993/library -libraryLayout tiles -UIPreferredContentSizeCategoryName $L; sleep 20; sim-use tap -x 218 -y 604 --device "$UDID" >/dev/null 2>&1; sleep 2
  for q in 1 2 3; do sim-use swipe --from 200,580 --to 200,260 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 3; snap per308b "bc-tile-$q"; pb "bc-tile-$q"; done
  launch -qaRoute add-via-search/211497 -qaAppearance light -UIPreferredContentSizeCategoryName $L; sleep 20
  sim-use tap "#rail.status" --wait-timeout 8 --device "$UDID" >/dev/null 2>&1; sleep 3; sim-use tap -x 317 -y 301 --device "$UDID" >/dev/null 2>&1; sleep 2; sim-use tap -x 100 -y 640 --device "$UDID" >/dev/null 2>&1; sleep 3
  sim-use tap "#gameBack" --wait-timeout 8 --device "$UDID" >/dev/null 2>&1; sleep 4; sim-use tap "#libraryTab-upcoming" --wait-timeout 8 --device "$UDID" >/dev/null 2>&1 || sim-use tap -x 279 -y 619 --device "$UDID" >/dev/null 2>&1; sleep 4
  fold 90 portrait || { echo "per308b tabletop: FOLD FAILED"; continue; }; sleep 12; snap per308b upcoming-tt; pb upcoming-tt ;;
per308c) # Quinn (#1215): Dice Gambit on the watchlist in the Upcoming tab, Closed then Tabletop, one launch. The picker has no per-tab button at the usual size, so its right half is tapped where the outline puts it.
  L=UICTContentSizeCategoryL
  pc() { sim-use ui --device "$UDID" 2>/dev/null | grep -Ei '(Dice|2026|released|expected|not out|watchlist|coming|out this|ooking for)' | cut -c1-200 | head -14 | sed "s/^/per308c $1: /"; }
  launch -qaRoute add-via-search/211497 -qaAppearance light -UIPreferredContentSizeCategoryName $L; sleep 20
  sim-use tap "#rail.status" --wait-timeout 8 --device "$UDID" >/dev/null 2>&1; sleep 3; sim-use tap -x 317 -y 301 --device "$UDID" >/dev/null 2>&1; sleep 2; sim-use tap -x 100 -y 640 --device "$UDID" >/dev/null 2>&1; sleep 3
  sim-use tap "#gameBack" --wait-timeout 8 --device "$UDID" >/dev/null 2>&1; sleep 4
  for k in 1 2 3; do
    r=$(sim-use ui --device "$UDID" 2>/dev/null | grep '#libraryTabPicker' | head -1); x=""; y=""
    read -r x y <<<"$(echo "$r" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3*0.75, $2+$4/2}')"
    echo "per308c tap $k: ${r:-NOT LISTED} at $x,$y" | cut -c1-160; [ -z "$y" ] || sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 5
    sim-use ui --device "$UDID" 2>/dev/null | grep -qE 'On your watchlist|Coming to PS5|Sorted by: Release' && break; done
  snap per308c upcoming-0; pc upcoming-0
  for q in 1 2; do sim-use swipe --from 200,560 --to 200,320 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap per308c "upcoming-$q"; pc "upcoming-$q"; done
  fold 90 portrait || { echo "per308c tabletop: FOLD FAILED"; continue; }; sleep 12; snap per308c upcoming-tt; pc upcoming-tt ;;
list307b) # Quinn, bug-307: what list307 missed, because its swipes began on the Sort menu or the pinned alerts offer. Largest text: the list, then Inzoi and Dice Gambit with the offer dismissed; Inzoi waits for its source search to end. Then Inzoi at the usual size.
  dl() { sim-use ui --device "$UDID" 2>/dev/null | grep -E '(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec|Q[1-4]|Released|Expected|released|expected|ooking for)' | cut -c1-200 | sed "s/^/list307b $1: /"; }
  sw() { if [ $(($1 % 2)) = 1 ]; then sim-use swipe --from 200,300 --to 200,40 --duration 0.8 --device "$UDID" >/dev/null 2>&1; else sim-use swipe --from 200,580 --to 200,320 --duration 0.8 --device "$UDID" >/dev/null 2>&1; fi; sleep 2; }
  launch -qaRoute quick/wishlist -libraryLayout list -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 6
  for q in 0 1 2 3 4 5 6 7 8 9; do sw $q; snap list307b "list-ax5-$q"; dl "list ax5-$q"; done
  for e in 279051:ax5 211497:ax5 279051:std; do id=${e%%:*}; z=${e#*:}; if [ $z = ax5 ]; then t=$AX5; nx=184; ny=589; n=6; else t=UICTContentSizeCategoryL; nx=218; ny=604; n=1; fi
    launch -qaRoute add-via-search/$id/library -libraryLayout tiles -qaAppearance light -UIPreferredContentSizeCategoryName $t; sleep 8
    sim-use tap -x $nx -y $ny --device "$UDID" >/dev/null 2>&1; sleep 2
    [ $id-$z = 279051-ax5 ] && sleep 120; for w in $(seq 1 15); do sim-use ui --device "$UDID" 2>/dev/null | grep -qi 'looking for' || break; sleep 8; done; echo "list307b $id $z: waited $w"
    snap list307b "$id-$z-0"; dl "$id $z-0"
    for q in $(seq 1 $n); do sw $q; snap list307b "$id-$z-$q"; dl "$id $z-$q"; done; done ;;
tags82b) # Quinn, #1205: the Library's own list, which tags82's single swipe did not reach. Light then dark, usual size.
  for a in light dark; do
    launch -qaRoute quick/wishlist -libraryLayout list -qaAppearance $a -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 6
    for q in 1 2 3 4; do sim-use swipe --from 200,580 --to 200,280 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 3; snap tags82b "$a-$q"; done; done ;;
tags82) # Quinn, #1205 (bug-293, bug-294): light then dark, usual size. The Library as a list with Owned, Watching and Wishlist rows (quick/wishlist), then the rail's own status list in Closed landscape and, last, Tabletop, scrolled to "Remove from library". Contrast is measured from these stills.
  L=UICTContentSizeCategoryL
  tl() { sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Owned|Wishlist|Watching|Remove from|rail.status' | cut -c1-170 | head -12 | sed "s/^/tags82 $1: /"; }
  for a in light dark; do
    launch -qaRoute quick/wishlist -libraryLayout list -qaAppearance $a -UIPreferredContentSizeCategoryName $L; sleep 6; snap tags82 "$a-list-0"; tl "$a list"
    sim-use swipe --from 233,560 --to 233,300 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 3; snap tags82 "$a-list-1"; tl "$a list-1"
    launch -qaRoute gamepage/dawnwalker -qaAppearance $a -qaOrientation landscape -UIPreferredContentSizeCategoryName $L; sleep 6
    sim-use tap "#rail.status" --wait-timeout 8 --device "$UDID" >/dev/null 2>&1; sleep 3; snap tags82 "$a-rail-0"; tl "$a rail"
    for q in 1 2 3; do r=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button +"(Owned|Wishlist|Watching|Playing now|Taking a break|Finished|Not set)' | tail -1 | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}'); read -r x y <<<"$r"; [ -n "${y:-}" ] || break
      sim-use swipe --from "$x,330" --to "$x,150" --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; done; snap tags82 "$a-rail-1"; tl "$a rail end"; done
  for a in light dark; do
    launch -qaRoute gamepage/dawnwalker -qaAppearance $a -UIPreferredContentSizeCategoryName $L; fold 90 portrait || { echo "tags82 $a tabletop: FOLD FAILED"; continue; }; sleep 12
    sim-use tap "#rail.status" --wait-timeout 8 --device "$UDID" >/dev/null 2>&1; sleep 3; snap tags82 "$a-tt-rail-0"; tl "$a tt"
    r=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button +"(Owned|Wishlist|Watching)' | tail -1 | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $1+$3/2}'); [ -n "$r" ] && for q in 1 2; do sim-use swipe --from "$r,880" --to "$r,600" --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; done; snap tags82 "$a-tt-rail-1"; tl "$a tt end"; done ;;
wttrest-4|wttrest-5|wttrest-10) # Quinn (Nadia, Fri 1 Jan): What to Test checks at the usual size on the freeze commit, by real taps, Closed. 4: +, Type it, "god of war". 5: the Upcoming half of the switch, then the list in steps. 10: run right after deldata-done (check 9), which leaves the app at first run: Take the tour, 7 Days to Die, Add 1 game, tip, alerts card, prompt. Check 6 is swipeback-std-open.
  wl() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1; }
  wxy() { echo "$1" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}'; }
  wt() { # wt <pattern> [x] [still]: taps a row whose middle is on screen; with x, scrolls towards it at that x
    local ln x y k f t; y=""
    for k in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do ln=$(wl "$1"); x=""; y=""; read -r x y <<<"$(wxy "$ln")"
      [ -n "$y" ] && [ "$y" -gt 60 ] && [ "$y" -lt 625 ] && break
      [ -n "${2:-}" ] || { [ "$k" -ge 4 ] && { y=""; break; }; sleep 3; continue; }
      if [ -z "$y" ] && [ "$k" -le 4 ]; then sleep 4; continue; fi
      f=560; t=300; [ "$2" = 340 ] && { f=520; t=400; }; [ -n "$y" ] && [ "$y" -le 60 ] && { f=300; t=420; }
      sim-use swipe --from "$2,$f" --to "$2,$t" --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; y=""; done
    echo "wttrest tap $1: ${ln:-NOT LISTED} at ${y:-NOT TAPPED}" | cut -c1-200; [ -n "$y" ] || return 1
    [ -n "${3:-}" ] && snap wttrest "$3"; sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 3; }
  L=UICTContentSizeCategoryL; ws() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$2" | cut -c1-190 | head -${3:-14} | sed "s/^/wttrest $1: /"; }
  case "$s" in
  *-4) launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $L; sleep 5; wt 'Button +"Add game'; sleep 3; snap wttrest 4-1-add; wt 'Button +"Type it'; sleep 3; snap wttrest 4-2-type-it
    wl '#addSearchField' | grep -q . && wt '#addSearchField'; sim-use type "god of war" --device "$UDID" >/dev/null 2>&1; sleep 6; snap wttrest 4-3-typed; ws typed 'addRow|addSearchField'
    sim-use swipe --from 180,330 --to 180,190 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 3; snap wttrest 4-4-scrolled; ws scrolled 'addRow' ;;
  *-5) launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $L; sleep 5; sim-use tap -x 278 -y 620 --device "$UDID" >/dev/null 2>&1; sleep 25
    for q in 0 1 2 3 4 5 6 7; do snap wttrest "5-upcoming-$q"; ws "upcoming $q" '"[^"]*(Coming to PS5|Coming|Early access|Q[1-4] 20|20[0-9][0-9])[^"]*"' 14 | grep -v 'qa-\|Checked'; sim-use swipe --from 233,560 --to 233,240 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; done ;;
  *-10) launch -UIPreferredContentSizeCategoryName $L; sleep 5; snap wttrest 10-0-first-run; wt 'Button +"Take the tour'; sleep 4; snap wttrest 10-1-pick; ws pick '7 Days|tourPick'
    if ! wl 'Button.*"7 Days to Die' | grep -q .; then wt '#tourPickSearch'; sim-use type "7 days to die" --device "$UDID" >/dev/null 2>&1; sleep 6; fi
    wt 'Button.*"7 Days to Die'; snap wttrest 10-2-picked; wt '#tourPickAdd'; sleep 3; snap wttrest 10-3-tip; ws tip 'Got it|ps5Status|newest|Not now'; sleep 25; snap wttrest 10-4-tip-later
    wt '"Got it'; sleep 4; snap wttrest 10-5-after-got-it; ws after-got-it 'Not now|Turn on|Know when|like a book|Get alerts'
    wt '"Not now'; sleep 5; snap wttrest 10-6-after-not-now; ws after-not-now 'like a book|Not now|Know when' ;;
  esac ;;
wtt3) # Quinn: What to Test check 1 to its end. Run 53038290081 proved the menu steps; its last part swiped 120 pt, and the Library settles back to the cover from there (CoverSettle), so this one swipes 260 pt to the tiles.
  wl() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1; }
  wxy() { echo "$1" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}'; }
  wt() { # wt <pattern> [x] [still]: taps a row whose middle is on screen; with x, scrolls towards it at that x
    local ln x y k f t; y=""
    for k in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do ln=$(wl "$1"); x=""; y=""; read -r x y <<<"$(wxy "$ln")"
      [ -n "$y" ] && [ "$y" -gt 60 ] && [ "$y" -lt 625 ] && break
      [ -n "${2:-}" ] || { [ "$k" -ge 4 ] && { y=""; break; }; sleep 3; continue; }
      if [ -z "$y" ] && [ "$k" -le 4 ]; then sleep 4; continue; fi
      f=560; t=300; [ "$2" = 340 ] && { f=520; t=400; }; [ -n "$y" ] && [ "$y" -le 60 ] && { f=300; t=420; }
      sim-use swipe --from "$2,$f" --to "$2,$t" --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; y=""; done
    echo "wtt3 tap $1: ${ln:-NOT LISTED} at ${y:-NOT TAPPED}" | cut -c1-200; [ -n "$y" ] || return 1
    [ -n "${3:-}" ] && snap wtt3 "$3"; sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 3; }
  launch -qaRoute gamepage/dawnwalker -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 5; snap wtt3 0-game
  wt '#rail.status'; wt '"Taking a break'; snap wtt3 1-break-chosen; wt '"Got stuck' 340 1-got-stuck; snap wtt3 2-after-reason
  echo "wtt3 menu still open after the reason: $(wl '"What stopped you|"Playing now' | cut -c1-80)"
  wl '"Playing now' | grep -q . || wt '#rail.status'; wt '"A year or more' 340 3-year-or-more; snap wtt3 4-after-year
  echo "wtt3 menu still open after the year: $(wl '"Playing now' | cut -c1-80)"
  wt '#gameBack'; snap wtt3 5-library; sim-use swipe --from 233,560 --to 233,300 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 3; snap wtt3 5-tiles; wt '#tile-dawnwalker' 233; sleep 3; snap wtt3 6-break-page
  sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Since your break|comebackCount|Heading' | cut -c1-200 | sed 's/^/wtt3 break page: /' ;;
wtt2) # Quinn: run 53029245249 sat on the std Closed Library (library/playing) 38 min: each outline read took about 22 s and no swipe moved the page. Is the app busy or is it the runner? Times every read and swipe, CPU, load and a stack sample on the Library and on a game page. Then check 1 by real taps from the game page.
  wl() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1; }
  wxy() { echo "$1" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}'; }
  wt() { # wt <pattern> [x] [still]: taps a row whose middle is on screen; with x, scrolls towards it at that x
    local ln x y k f t; y=""
    for k in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do ln=$(wl "$1"); x=""; y=""; read -r x y <<<"$(wxy "$ln")"
      [ -n "$y" ] && [ "$y" -gt 60 ] && [ "$y" -lt 625 ] && break
      [ -n "${2:-}" ] || { [ "$k" -ge 4 ] && { y=""; break; }; sleep 3; continue; }
      if [ -z "$y" ] && [ "$k" -le 4 ]; then sleep 4; continue; fi
      f=520; t=400; [ -n "$y" ] && [ "$y" -le 60 ] && { f=300; t=420; }
      sim-use swipe --from "$2,$f" --to "$2,$t" --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; y=""; done
    echo "wtt1 tap $1: ${ln:-NOT LISTED} at ${y:-NOT TAPPED}" | cut -c1-200; [ -n "$y" ] || return 1
    [ -n "${3:-}" ] && snap wtt1 "$3"; sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 3; }
  ld() { local a b n; a=$(date +%s); n=$(sim-use ui --device "$UDID" 2>&1 | wc -l | tr -d ' '); b=$(date +%s); echo "wtt2 $1: outline $n lines in $((b-a)) s, app cpu $(ps -o %cpu= -p "${pid:-0}" 2>/dev/null | tr -d ' ')%, load $(sysctl -n vm.loadavg), scroll $(sim-use ui --device "$UDID" 2>/dev/null | grep -o 'frames[^…]*' | head -1 | cut -c1-40)"; }
  for v in library/playing gamepage/dawnwalker library/playing; do n=$(echo $v | tr '/' '-'); launch -qaRoute $v -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL
    pid=$(pgrep -f 'Playscribe.app/Playscribe' | head -1); echo "wtt2 $v pid ${pid:-none}"; ld "$n at start"; [ -n "$pid" ] && sample "$pid" 3 -file "$OUT/wtt2-$n-sample.txt" >/dev/null 2>&1
    a=$(date +%s); r=$(sim-use swipe --from 233,560 --to 233,300 --duration 0.8 --device "$UDID" 2>&1 | tail -1 | cut -c1-160); echo "wtt2 $n swipe took $(( $(date +%s)-a )) s: $r"; sleep 2; ld "$n after swipe"; done
  snap wtt2 0-library; ps -Ao %cpu,comm -r | head -8 | sed 's/^/wtt2 top: /'
  launch -qaRoute gamepage/dawnwalker -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 5; snap wtt1 0-game
  wt '#rail.status'; wt '"Taking a break'; snap wtt1 1-break-chosen; wt '"Got stuck' 340 1-got-stuck; snap wtt1 2-after-reason
  echo "wtt1 menu still open after the reason: $(wl '"What stopped you|"Playing now' | cut -c1-80)"
  wl '"Playing now' | grep -q . || wt '#rail.status'; wt '"A year or more' 340 3-year-or-more; snap wtt1 4-after-year
  echo "wtt1 menu still open after the year: $(wl '"Playing now' | cut -c1-80)"
  wt '#gameBack'; snap wtt1 5-library; wt '#tile-dawnwalker' 233; sleep 3; snap wtt1 6-break-page
  sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Since your break|comebackCount|Heading' | cut -c1-200 | sed 's/^/wtt1 break page: /' ;;
wtt1) # Quinn (Mara, #1203): What to Test check 1 whole, by real taps. In Closed the menu is longer than the screen and scrolls. Run 53016328347 read an empty first list and swiped past the tile, so this one waits while the row isn't listed and scrolls towards it once it is.
  wl() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1; }
  wxy() { echo "$1" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}'; }
  wt() { # wt <pattern> [x] [still]: taps a row whose middle is on screen; with x, scrolls towards it at that x
    local ln x y k f t; y=""
    for k in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do ln=$(wl "$1"); x=""; y=""; read -r x y <<<"$(wxy "$ln")"
      [ -n "$y" ] && [ "$y" -gt 60 ] && [ "$y" -lt 625 ] && break
      [ -n "${2:-}" ] || { [ "$k" -ge 4 ] && { y=""; break; }; sleep 3; continue; }
      if [ -z "$y" ] && [ "$k" -le 4 ]; then sleep 4; continue; fi
      f=520; t=400; [ -n "$y" ] && [ "$y" -le 60 ] && { f=300; t=420; }
      sim-use swipe --from "$2,$f" --to "$2,$t" --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; y=""; done
    echo "wtt1 tap $1: ${ln:-NOT LISTED} at ${y:-NOT TAPPED}" | cut -c1-200; [ -n "$y" ] || return 1
    [ -n "${3:-}" ] && snap wtt1 "$3"; sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 3; }
  launch -qaRoute library/playing -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 15; snap wtt1 0-library
  wt '#tile-dawnwalker' 233; sleep 3; snap wtt1 0-game; wt '#rail.status'; wt '"Taking a break'; snap wtt1 1-break-chosen; wt '"Got stuck' 340 1-got-stuck; snap wtt1 2-after-reason
  echo "wtt1 menu still open after the reason: $(wl '"What stopped you|"Playing now' | cut -c1-80)"
  wl '"Playing now' | grep -q . || wt '#rail.status'; wt '"A year or more' 340 3-year-or-more; snap wtt1 4-after-year
  echo "wtt1 menu still open after the year: $(wl '"Playing now' | cut -c1-80)"
  wt '#gameBack'; snap wtt1 5-library; wt '#tile-dawnwalker' 233; sleep 3; snap wtt1 6-break-page
  sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Since your break|comebackCount|Heading' | cut -c1-200 | sed 's/^/wtt1 break page: /' ;;
wtt) # Quinn (Mara, #1203): the 0.8.1 What to Test steps no still shows, by real taps on the final main. Check 1 (break set from the game controller menu, then the tile), 7 (Stardew Valley's own same-name groups), 8 (largest text: god of war in Type it, Upcoming), then 2 (fold with the break page open; last, as a failed fold ends the run).
  L=UICTContentSizeCategoryL
  wl() { sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1; }
  wxy() { echo "$1" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}'; }
  wt() { local ln x y; ln=$(wl "$1"); read -r x y <<<"$(wxy "$ln")"; echo "wtt tap $1: ${ln:-NOT LISTED}" | cut -c1-200; [ -n "$y" ] || return 1; sim-use tap -x "$x" -y "$y" --device "$UDID" >/dev/null 2>&1; sleep 3; }
  wbreak() { # $1 = still prefix: sets the break from the game page's controller menu, then Library, then the tile
    wt '#rail.status'; snap wtt "$1-1-menu"; wt '"Taking a break'; snap wtt "$1-2-break"
    wl '"Got stuck' | grep -q . || wt '#rail.status'; snap wtt "$1-3-reasons"; wt '"Got stuck'
    wl '"A year or more' | grep -q . || wt '#rail.status'; snap wtt "$1-4-when"; wt '"A year or more'; sleep 2; snap wtt "$1-5-set"
    wt '#gameBack'; sleep 2; snap wtt "$1-6-library"; }
  launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $L; sleep 8
  wtile() { for q in 1 2 3 4; do y=$(wxy "$(wl '#tile-dawnwalker')" | awk '{print $2}'); [ -n "$y" ] && [ "$y" -gt 80 ] && [ "$y" -lt 600 ] && break; sim-use swipe --from 233,560 --to 233,300 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; done; wt '#tile-dawnwalker'; sleep 3; }
  wtile; snap wtt 1-0-game; wbreak 1; wtile; snap wtt 1-7-break-page
  sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Since your break|comebackCount|Heading' | cut -c1-200 | sed 's/^/wtt break page: /'
  launch -qaRoute add-via-search/17000 -UIPreferredContentSizeCategoryName $L; sleep 25; snap wtt 7-0-stardew
  for g in New Fixed; do for q in $(seq 0 14); do y=$(wxy "$(wl "\"Quality of life changes, $g")" | awk '{print $2}'); [ -n "$y" ] && [ "$y" -gt 150 ] && [ "$y" -lt 560 ] && break; sim-use swipe --from 233,520 --to 233,360 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; done; snap wtt "7-1-$g-shut"; done
  wt '"Quality of life changes, Fixed'; snap wtt 7-2-fixed-open
  sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Quality of life|Heading' | cut -c1-170 | sed 's/^/wtt stardew after tap: /'
  for q in 1 2 3 4 5; do wl '"Quality of life changes, New' | grep -q . && break; sim-use swipe --from 233,300 --to 233,460 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; done; snap wtt 7-3-new-still-shut
  sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Quality of life|Heading' | cut -c1-170 | sed 's/^/wtt stardew new: /'
  launch -qaRoute add/picked/god+of+war -UIPreferredContentSizeCategoryName $AX5; sleep 12; snap wtt 8-ax5-gow-0
  for q in 1 2 3; do sim-use swipe --from 180,480 --to 180,260 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap wtt "8-ax5-gow-$q"; done
  sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'god of war|get PS5' | cut -c1-200 | sed 's/^/wtt gow: /'
  launch -qaRoute library/upcoming -UIPreferredContentSizeCategoryName $AX5; sleep 20
  for q in 0 1 2 3 4; do snap wtt "8-ax5-upcoming-$q"; sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; done
  launch -qaRoute comeback/dawnwalker/stuck/yearormore -UIPreferredContentSizeCategoryName $L; sleep 8; snap wtt 2-0-closed
  fold 90 portrait || { echo "wtt: FOLD FAILED"; continue; }; sleep 12; snap wtt 2-1-tabletop; sleep 9; snap wtt 2-2-tabletop-later ;;
tabchanges) # Quinn, #1200 (bug-299): Tabletop's page listing all of an update's changes says "Changes", not "Fixes". Standard, then AX5. launch always starts Closed, so the fold comes after it (run 52965348121 stayed Closed).
  for c in UICTContentSizeCategoryL $AX5; do n=std; [ "$c" = "$AX5" ] && n=ax5
    launch -qaRoute notes-structure/dawnwalker/scrolled -UIPreferredContentSizeCategoryName $c; sleep 6
    fold 90 portrait || { echo "tabchanges $n: FOLD FAILED"; continue; }; sleep 14; snap tabchanges "$n"
    echo "tabchanges $n: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Fixes|Changes|listed change|Next' | cut -c1-220 | tr '\n' ';')"; done ;;
genredark) # Quinn, #1196: the chosen Genre button in dark; in run 52963696472 both dark swipes moved nothing.
  launch -qaRoute "genre/Role-playing+(RPG)" -qaAppearance dark -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 12
  for q in 1 2 3 4 5 6; do sim-use swipe --from 180,600 --to 180,330 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 3
    y=$(sim-use ui --device "$UDID" 2>/dev/null | grep '#libraryGenreMenu' | head -1); echo "genredark $q: ${y:-not listed}" | cut -c1-200; [ -n "$y" ] && break; done
  snap genredark end ;;
faint2) # Quinn, #1196: the two pieces of text "faint" never reached. The Announced tag is drawn in the Updates list, not on the update page; the Genre button needs the Library scrolled from mid-screen (margin swipes moved nothing). Closed, standard, light then dark.
  for a in light dark; do
    launch -qaRoute ps5-state/dawnwalker/announced -qaAppearance $a -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 5
    sim-use tap -x 418 -y 523 --device "$UDID" >/dev/null 2>&1; sleep 3; snap faint2 "tag-$a"
    launch -qaRoute "genre/Role-playing+(RPG)" -qaAppearance $a -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 5
    for q in 1 2; do sim-use swipe --from 233,560 --to 233,300 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap faint2 "genre-$a-$q"; done; done ;;
faint) # Quinn, #1196 (bug-290, bug-292): small text too faint in light. Closed, standard, light then dark: the day-one line, the Announced tag, the Genre button with a genre chosen. Contrast is measured from these stills.
  for a in light dark; do
    for r in dayone/dawnwalker/open ps5-state/dawnwalker/announced; do n=${r%%/*}
      launch -qaRoute $r -qaAppearance $a -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 6; snap faint "$n-$a"
      sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Install this|Announced' | cut -c1-200 | sed "s/^/faint $n-$a: /"
      sim-use swipe --from 6,520 --to 6,340 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 2; snap faint "$n-$a-s1"; done
    launch -qaRoute "genre/Role-playing+(RPG)" -qaAppearance $a -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 6
    for q in 1 2 3 4 5 6 7 8; do y=$(sim-use ui --device "$UDID" 2>/dev/null | grep '#libraryGenreMenu' | head -1 | grep -o '([0-9-]*,[0-9-]* [0-9]*x[0-9]*)' | tail -1 | tr '(),x' '    ' | awk '{print $2}')
      [ -n "$y" ] && [ "$y" -gt 60 ] && [ "$y" -lt 520 ] && break; sim-use swipe --from 6,520 --to 6,360 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 2; done
    snap faint "genre-$a"; done ;;
clockpair) # Quinn, bug-286 (Iris): the white clock seen or not seen, on main and on the fix. Open landscape, light, largest text, a genre chosen (as in sortgenre, where it showed twice). A still at EVERY swipe, with the tone log read before and after it, so a still can never be claimed for a moment it does not show.
  t0=$(date '+%Y-%m-%d %H:%M:%S'); launch -qaRoute "genre/Role-playing+(RPG)" -qaAppearance light -qaToneLog YES -UIPreferredContentSizeCategoryName $AX5; sleep 4
  tone() { xcrun simctl spawn "$UDID" log show --info --start "$t0" --style compact --predicate 'category == "tone"' 2>/dev/null | tail -1 | sed 's/.*tone: //' | cut -c1-600; }
  if fold 180 landscape-left; then sleep 6; snap clockpair 0
    for q in 1 2 3 4 5 6 7 8; do sim-use swipe --from 6,520 --to 6,440 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 3; echo "clockpair $q before: $(tone)"; snap clockpair "$q"; echo "clockpair $q after:  $(tone)"; done
  else echo "clockpair: FOLD FAILED"; fi ;;
clockcut) # Quinn, bug-286 (Max, Nadia): Open landscape, light, two cards. Scroll down the margin until the card on screen is cut by the top edge, then until it is gone, at the largest text, AX2 and standard. The tone log says why the clock has its colour. Run on main (white) and on the fix (black).
  for v in ${CLOCK_SIZES:-ax5}; do z=$AX5; case $v in std) z=UICTContentSizeCategoryL;; ax2) z=UICTContentSizeCategoryAccessibilityL;; esac; t0=$(date '+%Y-%m-%d %H:%M:%S'); cut=0
    launch -qaRoute sort/updated -qaAppearance light -qaToneLog YES -UIPreferredContentSizeCategoryName $z; sleep 4; fold 180 landscape-left || { echo "clockcut $v: FOLD FAILED"; continue; }; sleep 6; snap clockcut "$v-0-top"
    tone() { xcrun simctl spawn "$UDID" log show --info --start "$t0" --style compact --predicate 'category == "tone"' 2>/dev/null | tail -1 | sed 's/.*tone: //' | cut -c1-600; }
    for q in 1 2 3 4 5 6 7 8 9 10 11 12; do sim-use swipe --from 6,520 --to 6,440 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 2; l=$(tone); echo "clockcut $v-$q: $l"
      if [ $v = std ]; then case $q in 2|3|4) snap clockcut "$v-$q";; 5) break;; esac; continue; fi
      read -r top bot <<<"$(grep -oE 'hero:x-?[0-9]+\.\.[0-9]+ y-?[0-9]+\.\.-?[0-9]+' <<<"$l" | head -1 | sed -E 's/.* y(-?[0-9]+)\.\.(-?[0-9]+)/\1 \2/')"
      [ -n "${bot:-}" ] || continue # an empty log read is not "the card has gone" (run 52923597402 stopped after one swipe)
      if [ "$bot" -le 0 ]; then snap clockcut "$v-gone"; break; fi
      if [ "$top" -lt 0 ] && [ "$bot" -gt 40 ] && [ $cut = 0 ]; then snap clockcut "$v-cut"; cut=1; fi; done; [ $v = std ] || echo "clockcut $v: cut position reached: $cut"
  done ;;
clockopenl) # Quinn, bug-286: light, two update cards, Library scrolled until the top card is cut by the top edge: the clock was white on cream in Open landscape at AX5. Open and Closed landscape, standard and AX5, a still per small swipe, with the app's own reason for the colour (tone log: two "hero" frames if the next card, off screen, is counted).
  for v in openl-std openl-ax5 closedl-std closedl-ax5; do z=$AX5; case $v in *std) z=UICTContentSizeCategoryL;; esac; t0=$(date '+%Y-%m-%d %H:%M:%S'); y1=560; y2=460; o=portrait
    case $v in closedl*) y1=360; y2=280; o=landscape;; esac
    launch -qaRoute sort/updated -qaAppearance light -qaToneLog YES -qaOrientation $o -UIPreferredContentSizeCategoryName $z; sleep 4
    case $v in openl*) fold 180 landscape-left || { echo "clockopenl $v: FOLD FAILED"; continue; }; sleep 6;; esac; snap clockopenl "$v-0"
    for q in 1 2 3 4; do sim-use swipe --from 300,$y1 --to 300,$y2 --duration 1 --device "$UDID" >/dev/null 2>&1; sleep 2; snap clockopenl "$v-$q"; echo "clockopenl $v-$q: $(xcrun simctl spawn "$UDID" log show --info --start "$t0" --style compact --predicate 'category == "tone"' 2>/dev/null | tail -1 | sed 's/.*tone: //' | cut -c1-600)"; done
  done ;;
plusclaim) # Quinn, #1185: the PS Plus card's claim date, whole on its line, day first. Closed, largest text then standard.
  for v in ax5 std; do z=$AX5; [ $v = std ] && z=UICTContentSizeCategoryL
    launch -qaRoute plus-demo -qaAppearance light -UIPreferredContentSizeCategoryName $z; sleep 4
    for i in $(seq 1 25); do l=$(sim-use ui --device "$UDID" 2>/dev/null | grep -i 'PS Plus, \|claim by' | grep -oE '\([0-9-]+,[0-9-]+ [0-9]+x[0-9]+\)' | tail -1 | tr '(),x' '    '); set -- $l
      [ $# = 4 ] && [ "$2" -ge 0 ] && [ $(($2+$4)) -le 560 ] && break
      sim-use swipe --from 200,480 --to 200,300 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1; done
    snap plusclaim "$v"; echo "plusclaim $v: $i swipes; $(sim-use ui --device "$UDID" 2>/dev/null | grep -i 'claim by\|PS Plus, ' | cut -c1-170 | tr '\n' ';')"; done ;;
undotap) # Quinn, #1183: does Undo on the held Removed toast answer at the largest text? Only the word Undo is the button; the outline lists the whole toast as one, so tap 41 pt above its bottom edge, 70 pt in.
  launch -qaRoute quick/undo/hold -qaAppearance light -UIPreferredContentSizeCategoryName $AX5; sleep 3; snap undotap 1-before
  f=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E '"Removed [^"]*Undo"' | head -1 | grep -oE '\([0-9]+,[0-9]+ [0-9]+x[0-9]+\)' | tr '(),x' '    '); echo "undotap: frame [$f]"
  set -- $f; [ $# = 4 ] && echo "undotap tap: $(sim-use tap -x $(($1+70)) -y $(($2+$4-41)) --device "$UDID" 2>&1 | tail -1 | cut -c1-160)"; sleep 5
  echo "undotap: Undo buttons left $(sim-use ui --device "$UDID" 2>/dev/null | grep -cE '"Removed [^"]*Undo"')"; snap undotap 2-after ;;
toastpage) # Quinn, bug-280's loop with a toast? Run 52852809621: no-notes-page at AX5 in Closed kept its "Added ... Undo" toast for 35 s with an empty screen list and dead swipes. CPU, stack and stills by size and pose.
  rm -rf /tmp/toastapp; cp -R "$(xcrun simctl get_app_container "$UDID" $B app)" /tmp/toastapp
  for v in ax5-closed-fresh1 ax5-closed-fresh2 ax5-closed ax5-landscape ax1-closed std-closed; do z=$AX5
    case $v in *fresh*) xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; xcrun simctl uninstall "$UDID" $B; rm -rf /tmp/toastinst; mkdir /tmp/toastinst; cp -R /tmp/toastapp /tmp/toastinst/App.app; xcrun simctl install "$UDID" /tmp/toastinst/App.app || { echo "toastpage $v: REINSTALL FAILED"; continue; };; esac; case $v in ax1*) z=UICTContentSizeCategoryAccessibilityM;; std*) z=UICTContentSizeCategoryL;; esac; o=portrait; case $v in *landscape) o=landscape;; esac
    launch -qaRoute no-notes-page/dawnwalker -qaAppearance light -qaOrientation $o -UIPreferredContentSizeCategoryName $z; sleep 3; snap toastpage "$v-0"
    for k in 1 2 3; do sleep 10; pid=$(pgrep -x Playscribe | head -1); echo "toastpage $v t=$k: outline $(sim-use ui --device "$UDID" 2>/dev/null | grep -c '@') lines; cpu $(ps -o %cpu=,time= -p "${pid:-1}")"
      [ $k = 1 ] && [ -n "$pid" ] && sample "$pid" 2 -file "$OUT/toastpage-$v-sample.txt" >/dev/null 2>&1; done
    snap toastpage "$v-1"; ll "toastpage $v"; done
  # Does Undo answer? The message is up for 8 s, so this only counts when the button was still listed.
  launch -qaRoute no-notes-page/dawnwalker -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityM; sleep 1
  echo "toastpage undo: listed $(sim-use ui --device "$UDID" 2>/dev/null | grep -cE '"[^"]*Undo') ; tap $(sim-use tap --label Undo --device "$UDID" 2>&1 | tail -1 | cut -c1-120)"; sleep 4; snap toastpage undo ;;
offerhang2) # Quinn, bug-280: how wide is the freeze (offerhang: AX5, pinned offer and pill, Closed to Tabletop, main thread at 100 % for good)? Smallest accessibility size, other poses, and back to Closed.
  for v in ax1-tabletop ax5-book ax5-openp ax5-openl ax5-tabletop; do z=$AX5; case $v in ax1*) z=UICTContentSizeCategoryAccessibilityM;; esac
    launch -qaRoute add-game-offer/dawnwalker/pill -UIPreferredContentSizeCategoryName $z; sleep 5
    case $v in *tabletop) fold 90 portrait;; *book) fold 120 landscape-left;; *openp) fold 180 portrait;; *openl) fold 180 landscape-left;; esac || { echo "offerhang2 $v: FOLD FAILED"; continue; }
    for k in 1 2 3; do sleep 12; pid=$(pgrep -x Playscribe | head -1); echo "offerhang2 $v t=$k: outline $(sim-use ui --device "$UDID" 2>/dev/null | grep -c '@') lines; cpu $(ps -o %cpu=,time= -p "${pid:-1}")"; done
    snap offerhang2 "$v"; ll "offerhang2 $v"; done ;;
offerhang) # Quinn: the pinned alerts offer at AX5 folded to Tabletop gave an EMPTY outline 20 s after the fold in 2 of 2 runs (52763318131, 52779894726). Is the app stuck? Outline lines, CPU and a stack sample over 60 s, with and without the pill, AX5 and std.
  for v in ax5-pill ax5-nopill std-pill; do z=$AX5; r=add-game-offer/dawnwalker/pill; case $v in std*) z=UICTContentSizeCategoryL;; esac; case $v in *nopill) r=add-game-offer/dawnwalker;; esac
    launch -qaRoute $r -UIPreferredContentSizeCategoryName $z; sleep 5; fold 90 portrait || echo "offerhang $v: FOLD FAILED"
    for k in 1 2 3 4; do sleep 12; pid=$(pgrep -x Playscribe | head -1)
      echo "offerhang $v t=$k: outline $(sim-use ui --device "$UDID" 2>/dev/null | grep -c '@') lines; cpu $(ps -o %cpu=,time= -p "${pid:-1}")"
      [ $k = 2 ] && [ -n "$pid" ] && sample "$pid" 2 -file "$OUT/offerhang-$v-sample.txt" >/dev/null 2>&1; done
    snap offerhang "$v"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Know when|Turn on alerts|Not now' | cut -c1-170 | sed "s/^/offerhang $v: /"
    sed -n '/main-thread/,/^ *[0-9]* Thread_/p' "$OUT/offerhang-$v-sample.txt" 2>/dev/null | head -70 | cut -c1-190 | sed "s/^/offerhang $v: /"
  done ;;
offerview|offerview-*) # Quinn (#1162 bug-264): demo Library, scroll in small steps until BOTH alerts-offer buttons are whole on screen, then a still. offerview-<std|ax5>-<closed|landscape|book|tabletop|openl>; default all ten.
  vs="ax5-book ax5-closed ax5-landscape ax5-tabletop ax5-openl std-book std-closed std-landscape std-tabletop std-openl"; case "$s" in offerview-*) vs="${s#offerview-}";; esac
  for v in $vs; do
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5;; esac; ori=portrait; case "$v" in *landscape) ori=landscape;; esac
    launch -qaRoute demo -qaOrientation $ori -UIPreferredContentSizeCategoryName $sz; sleep 6
    sx=200; sa=500; sb=420; lo=40; hi=640
    case "$v" in *landscape) sa=360; sb=280; lo=6; hi=440 ;;
      *book) fold 120 landscape-left || { echo "offerview $v: FOLD FAILED"; continue; }; sleep 10; sx=200; sa=520; sb=440; lo=20; hi=630 ;;
      *openl) fold 180 landscape-left || { echo "offerview $v: FOLD FAILED"; continue; }; sleep 10; sx=300; sa=520; sb=440; lo=20; hi=630 ;;
      *openp) fold 180 portrait || { echo "offerview $v: FOLD FAILED"; continue; }; sleep 10; sx=8; sa=700; sb=600; lo=110; hi=840 ;;
      *tabletop) fold 90 portrait || { echo "offerview $v: FOLD FAILED"; continue; }; sleep 12; sx=12; sa=860; sb=780; lo=496; hi=930 ;; esac
    case "$v" in ax5*) sx=8;; esac # the margin: a swipe that starts on the Sort chip opens its menu (run 52670754473)
    ok=no; for k in $(seq 0 40); do
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      ok=$(echo "$ui" | grep -E 'Button +"(Turn on alerts|Not now)"|Heading +"(Know when|Alerts are off)' | python3 -c "
import re,sys
r=[tuple(map(float,m)) for l in sys.stdin for m in re.findall(r'\((-?[\d.]+),(-?[\d.]+) ([\d.]+)x([\d.]+)\)',l)[-1:]]
print('yes' if len(r)>=3 and all(y>=$lo and y+h<=$hi for x,y,w,h in r) else 'no')")
      [ "$ok" = yes ] && break
      ty=$(echo "$ui" | grep -E 'Button +"Turn on alerts"' | grep -o '([0-9.-]*,[0-9.-]*' | tail -1 | cut -d, -f2); echo "offerview $v step $k: turn-on y=${ty:-none}"
      # Gone past the card (its button is above the visible part): come back in smaller steps.
      hy=$(echo "$ui" | grep -E 'Heading +"(Know when|Alerts are off)' | grep -o '([0-9.-]*,[0-9.-]*' | tail -1 | cut -d, -f2)
      # Seen but not whole: creep, with no flick (run 52779894726: a flick of 80 pt moved the card 215 to 264).
      if [ -n "$ty" ] && [ -n "$hy" ] && [ "${hy%.*}" -ge $lo ]; then sim-use swipe --from $sx,$sa --to $sx,$((sa-45)) --duration 2 --device "$UDID" >/dev/null 2>&1
      elif [ -n "$ty" ]; then sim-use swipe --from $sx,$sb --to $sx,$((sb+50)) --duration 0.8 --device "$UDID" >/dev/null 2>&1
      else sim-use swipe --from $sx,$sa --to $sx,$sb --duration 0.5 --device "$UDID" >/dev/null 2>&1; fi; sleep 1.5; done
    echo "offerview $v: both buttons whole: $ok after $k swipes"; echo "$ui" | grep -E 'Know when|Turn on alerts|Not now' | cut -c1-170 | sed "s/^/offerview $v: /"; snap offerview "$v"
  done ;;
samename|samename-*) # Quinn (Remy, #1164 bug-265): samename/dawnwalker opens with every change group shut; scroll to Fixed's "Quality of life changes", still, tap it, still, tap again, still. samename-<std|ax5>-<closed|openp|book>; default std-closed std-openp ax5-closed ax5-book.
  vs="std-closed std-openp ax5-closed ax5-book"; case "$s" in samename-*) vs="${s#samename-}";; esac
  for v in $vs; do
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5;; esac
    launch -qaRoute samename/dawnwalker -UIPreferredContentSizeCategoryName $sz; sleep 8
    sx=233; sa=520; sb=320; lo=150; hi=560
    case "$v" in *openp) fold 180 portrait || { echo "samename $v: FOLD FAILED"; continue; }; sleep 12; sx=333; sa=700; sb=450; hi=800 ;; *book) fold 120 landscape-left || { echo "samename $v: FOLD FAILED"; continue; }; sleep 12; sx=680; sa=460; sb=260; lo=80; hi=520 ;; esac
    smline() { sim-use ui --device "$UDID" 2>/dev/null | grep -E '"Quality of life changes, Fixed' | head -1; }
    smxy() { echo "$1" | grep -o '([0-9.-]*,[0-9.-]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d %d", $1+$3/2, $2+$4/2}'; }
    smlist() { sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Quality of life|Added a button|Fixed the cursor|Heading' | cut -c1-170 | sed "s/^/samename $v $1: /"; }
    smy=""; for k in $(seq 0 24); do ln=$(smline); read -r smx smy <<<"$(smxy "$ln")"; [ -n "$smy" ] && [ "$smy" -gt $lo ] && [ "$smy" -lt $hi ] && break; smy=""
      sim-use swipe --from $sx,$sa --to $sx,$sb --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; done
    if [ -z "$smy" ]; then echo "samename $v: Fixed group NOT REACHED"; snap samename "$v-0-not-reached"; smlist not-reached; continue; fi
    snap samename "$v-1-shut"; smlist shut
    sim-use tap -x $smx -y $smy --device "$UDID" >/dev/null 2>&1; echo "samename $v: tapped Fixed at $smx,$smy"; sleep 3; snap samename "$v-2-fixed-open"; smlist open
    sim-use tap -x $smx -y $smy --device "$UDID" >/dev/null 2>&1; sleep 3; snap samename "$v-3-shut-again"; smlist shut-again
  done ;;
tourprompt|tourprompt-first) # Quinn (Iris hold 8201180901, #1143): Closed std, the alerts offer left up for more than 60 s, then Not now, then a still about 3 s later: the Book prompt must show on its own (it hides itself after 20 s).
  launch -qaRoute tour/deadend/200611/done -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 8
  ln=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E '#outerNoticeNotNow' | head -1); echo "tourprompt notice Not now: ${ln:-NONE}"
  # The /done route ends the tour after a fixed 2 s; on a slow first load the last tip is still up (run 52623000148), so tap its Done first.
  dn=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button +"Done"' | head -1); echo "tourprompt tip Done: ${dn:-NONE}"
  if [ -n "$dn" ]; then sim-use tap -x 299 -y 476 --device "$UDID" >/dev/null 2>&1; sleep 5; fi
  snap tourprompt "0-before-notice-tap"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-150 | sed 's/^/tourprompt before-notice-tap: /'
  sim-use tap -x 191 -y 594 --device "$UDID" >/dev/null 2>&1; t0=$(date +%s); sleep 5; snap tourprompt "1-offer-up"
  sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-150 | sed 's/^/tourprompt offer-up: /'
  while [ $(( $(date +%s) - t0 )) -lt 80 ]; do sleep 2; done
  echo "tourprompt: offer Not now tapped at 210,604, $(( $(date +%s) - t0 )) s after the notice closed"
  sim-use tap -x 210 -y 604 --device "$UDID" >/dev/null 2>&1; echo "tourprompt: tap done $(date -u +%H:%M:%SZ)"; sleep 3; snap tourprompt "2-after-not-now-3s"
  sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-150 | sed 's/^/tourprompt after: /'
  sleep 25; snap tourprompt "3-later"
  [ "$s" = tourprompt-first ] && continue
  # second launch: Turn on alerts instead; the prompt must not show while iPhone's permission alert is up
  launch -qaRoute tour/deadend/200611/done -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 8
  sim-use tap -x 191 -y 594 --device "$UDID" >/dev/null 2>&1; sleep 6; snap tourprompt "4-second-offer-up"
  sim-use tap -x 97 -y 604 --device "$UDID" >/dev/null 2>&1; echo "tourprompt: Turn on alerts tapped at 97,604"; sleep 5; snap tourprompt "5-permission-alert"
  sim-use ui --device "$UDID" 2>/dev/null | cut -c1-150 | head -30 | sed 's/^/tourprompt permission: /' ;;
tourdead2|tourdead2-*) # Quinn (Iris hold, #1143): what tourdead could not reach. tourdead2-<std|ax5>-<closed|tabletop|open>; default ax5-closed ax5-tabletop std-closed std-open. Route tour/deadend/200611/done: scroll the outer notice to its Not now and tap it, still of the Library with the alerts offer, scroll once, still, tap the offer Not now, still of what follows (Book prompt is Closed only).
  vs="ax5-closed ax5-tabletop std-closed std-open"; case "$s" in tourdead2-*) vs="${s#tourdead2-}";; esac
  for v in $vs; do
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5 ;; esac
    case "$v" in *tabletop) sx=333; sa=900; sb=600 ;; *open) sx=333; sa=800; sb=400 ;; *) sx=233; sa=560; sb=200 ;; esac
    tapl() { # tapl <label regex> : tap the first element whose line matches; prints NONE when absent
      e=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1); echo "tourdead2 $v tap '$1': ${e:-NONE}"
      ex=$(echo "$e" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $1+$3/2}'); ey=$(echo "$e" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $2+$4/2}')
      [ -n "$ex" ] && sim-use tap -x $ex -y $ey --device "$UDID" >/dev/null 2>&1 && return 0; return 1; }
    olines() { sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-150 | head -${2:-30} | sed "s/^/tourdead2 $v $1: /"; }
    launch -qaRoute tour/deadend/200611/done -UIPreferredContentSizeCategoryName $sz; sleep 8
    case "$v" in *tabletop) fold 90 portrait || { echo "tourdead2 $v: FOLD FAILED"; continue; }; sleep 14 ;; *open) fold 180 portrait || { echo "tourdead2 $v: FOLD FAILED"; continue; }; sleep 12 ;; esac
    snap tourdead2 "$v-1-outer-notice"; olines notice 20
    for k in 0 1 2 3 4 5; do
      tapl '"Not now"' && break
      sim-use swipe --from $sx,$sa --to $sx,$sb --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2
    done
    sleep 5; snap tourdead2 "$v-2-after-notice"; olines after-notice 30
    sim-use swipe --from $sx,$sa --to $sx,$sb --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap tourdead2 "$v-3-offer-scrolled"; olines offer-scrolled 30
    if tapl '#alertsNotNow|"Not now"'; then sleep 5; snap tourdead2 "$v-4-after-offer-not-now"; olines after-offer 30
    elif [ "$v" = std-closed ]; then echo "tourdead2 $v: offer Not now not listed, blind tap at 210,604 (beside Turn on alerts 32,582 131x44)"; sim-use tap -x 210 -y 604 --device "$UDID" >/dev/null 2>&1; sleep 5; snap tourdead2 "$v-4-after-offer-blind"; olines after-offer-blind 30; sleep 6; snap tourdead2 "$v-5-later"; fi
    # one more step: the tour's own last tip (2 of 2) has Done; the Book prompt (Closed) comes after it
    if tapl '"Done"'; then sleep 5; snap tourdead2 "$v-6-after-tip-done"; olines after-tip-done 30; sleep 6; snap tourdead2 "$v-7-later"
    elif [ "$v" = std-closed ]; then echo "tourdead2 $v: Done not listed, blind tap at 299,476 (Done as listed in run 52472272425: 264,454 71x44)"; sim-use tap -x 299 -y 476 --device "$UDID" >/dev/null 2>&1; sleep 5; snap tourdead2 "$v-6-after-blind-done"; olines after-blind-done 30; sleep 6; snap tourdead2 "$v-7-later"; olines later 30; fi
  done ;;
tourfirst|tourfirst-*) # Quinn (Max, #1144 mf-05): tour/first/dawnwalker, alerts offer pinned. tourfirst-<std|ax3|ax5>-<closed|landscape|book|tabletop>; default six: std-closed ax5-closed std-landscape ax5-book ax3-tabletop ax5-tabletop. Stills before and after Not now; outline of the first screen.
  vs="std-closed ax5-closed ax5-book ax5-tabletop"; case "$s" in tourfirst-*) vs="${s#tourfirst-}";; esac
  for v in $vs; do
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5;; ax3*) sz=UICTContentSizeCategoryAccessibilityXL;; esac
    ori=portrait; case "$v" in *landscape) ori=landscape;; esac
    launch -qaRoute tour/first/dawnwalker -qaOrientation $ori -UIPreferredContentSizeCategoryName $sz; sleep 8
    case "$v" in *book) fold 120 landscape-left || { echo "tourfirst $v: FOLD FAILED"; continue; }; sleep 12 ;; *tabletop) fold 90 portrait || { echo "tourfirst $v: FOLD FAILED"; continue; }; sleep 14 ;; esac
    snap tourfirst "$v-1-first-screen"; ui=$(sim-use ui --device "$UDID" 2>/dev/null); echo "$ui" | grep -E 'Button|Heading|StaticText' | cut -c1-150 | head -30 | sed "s/^/tourfirst $v first: /"
    gi=$(echo "$ui" | grep -E '#tourTipGotIt|"Got it"' | head -1)
    if [ -z "$gi" ]; then echo "tourfirst $v got-it NOT LISTED; full outline follows"; echo "$ui" | cut -c1-170 | head -60 | sed "s/^/tourfirst $v fulllist: /"
      case "$v" in *tabletop) sim-use tap -x 104 -y 873 --device "$UDID" >/dev/null 2>&1; echo "tourfirst $v blind tap at 104,873 (Got it as seen in the 2f7b6eee still)"; sleep 5; snap tourfirst "$v-1a-after-blind-got-it"; ui=$(sim-use ui --device "$UDID" 2>/dev/null); echo "$ui" | grep -E 'Button|Heading|StaticText' | cut -c1-150 | head -30 | sed "s/^/tourfirst $v after-blind: /" ;; esac
    fi
    echo "tourfirst $v got-it: ${gi:-NONE}"
    gx=$(echo "$gi" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $1+$3/2}'); gy=$(echo "$gi" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $2+$4/2}')
    if [ -n "$gx" ]; then sim-use tap -x $gx -y $gy --device "$UDID" >/dev/null 2>&1; sleep 5; snap tourfirst "$v-1b-after-got-it"; ui=$(sim-use ui --device "$UDID" 2>/dev/null); echo "$ui" | grep -E 'Button|Heading|StaticText' | cut -c1-150 | head -30 | sed "s/^/tourfirst $v after-got-it: /"; fi
    # #1144: in Tabletop AX5 the outline drops Not now though its words show at 306,927; tap it there, with no scroll first
    if [ "$v" = ax5-tabletop ] && ! echo "$ui" | grep -q '"Not now"'; then echo "tourfirst $v blind tap on Not now at 306,927"; sim-use tap -x 306 -y 927 --device "$UDID" >/dev/null 2>&1; sleep 5; snap tourfirst "$v-1d-after-blind-not-now"; sim-use ui --device "$UDID" 2>/dev/null | cut -c1-150 | head -30 | sed "s/^/tourfirst $v after-blind-not-now: /"; continue; fi
    if ! echo "$ui" | grep -q '"Not now"'; then
      sx=233; sa=560; sb=200; case "$v" in *book) sx=700; sa=500; sb=150;; *tabletop) sx=333; sa=900; sb=600;; esac
      for k in 1 2 3 4; do
        sim-use swipe --from $sx,$sa --to $sx,$sb --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2
        snap tourfirst "$v-1c-scroll-$k"; ui=$(sim-use ui --device "$UDID" 2>/dev/null); echo "$ui" | grep -E 'Button|Heading|StaticText' | cut -c1-150 | head -24 | sed "s/^/tourfirst $v scroll-$k: /"
        echo "$ui" | grep -q '"Not now"' && break
      done
    fi
    nn=$(echo "$ui" | grep -E '"Not now"' | head -1); echo "tourfirst $v not-now: ${nn:-NONE}"
    nx=$(echo "$nn" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $1+$3/2}'); ny=$(echo "$nn" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $2+$4/2}')
    if [ -n "$nx" ]; then sim-use tap -x $nx -y $ny --device "$UDID" >/dev/null 2>&1; sleep 5; snap tourfirst "$v-2-after-not-now"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-150 | head -24 | sed "s/^/tourfirst $v after: /"; fi
  done ;;
decklikely|decklikely-*) # Quinn (Theo, #1150 mf-03): a likely row 30+ days old is not a deck card; the tile reads Out on PC. decklikely-<std|ax5>-<closed|book|tabletop|open>; default std-closed ax5-closed. Demo Library first (deck unchanged), then the ps5-state/dawnwalker/live-assumed/old route, then back to the Library.
  vs="std-closed ax5-closed"; case "$s" in decklikely-*) vs="${s#decklikely-}";; esac
  for v in $vs; do
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5;; esac
    pose() { case "$v" in *book) fold 120 landscape-left; sleep 12;; *tabletop) fold 90 portrait; sleep 14;; *open) fold 180 landscape-left; sleep 12;; esac; }
    launch -qaRoute demo -UIPreferredContentSizeCategoryName $sz; sleep 6; pose; snap decklikely "$v-1-demo-library"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-150 | head -24 | sed "s/^/decklikely $v demo: /"
    launch -qaRoute ps5-state/dawnwalker/live-assumed/old -UIPreferredContentSizeCategoryName $sz; sleep 6; pose; snap decklikely "$v-2-old-likely-update"
    ui=$(sim-use ui --device "$UDID" 2>/dev/null); echo "$ui" | grep -E 'Button|Heading|StaticText' | cut -c1-150 | head -20 | sed "s/^/decklikely $v update: /"
    bk=$(echo "$ui" | grep -E '#gameBack|#back|"Back' | head -1); echo "decklikely $v back: ${bk:-NONE}"
    bx=$(echo "$bk" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $1+$3/2}'); by=$(echo "$bk" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $2+$4/2}')
    if [ -n "$bx" ]; then sim-use tap -x $bx -y $by --device "$UDID" >/dev/null 2>&1; else sim-use swipe --from 2,400 --to 300,400 --duration 0.4 --device "$UDID" >/dev/null 2>&1; fi; sleep 5
    snap decklikely "$v-3-library-after-back"; sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Button|Heading|StaticText' | cut -c1-150 | head -30 | sed "s/^/decklikely $v library: /"
  done ;;
libtiles|libtiles-*) # Quinn (Max, #1145 mf-08): demo Library tile captions. libtiles-<std|ax3|ax5>-<closed|book|open|tabletop>; default std-closed ax5-closed. Scrolls until a #tile- is listed, then a still and every tile line (caption words) so main and the PR can be compared line by line.
  vs="std-closed ax5-closed"; case "$s" in libtiles-*) vs="${s#libtiles-}";; esac
  for v in $vs; do
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5;; ax3*) sz=UICTContentSizeCategoryAccessibilityXL;; esac
    launch -qaRoute demo -UIPreferredContentSizeCategoryName $sz; sleep 7
    case "$v" in *book) fold 120 landscape-left || { echo "libtiles $v: FOLD FAILED"; continue; }; sleep 12 ;; *open) fold 180 portrait || { echo "libtiles $v: FOLD FAILED"; continue; }; sleep 12 ;; *tabletop) fold 90 portrait || { echo "libtiles $v: FOLD FAILED"; continue; }; sleep 14 ;; esac
    for k in 0 1 2 3 4 5 6; do
      ui=$(sim-use ui --device "$UDID" 2>/dev/null); tl=$(echo "$ui" | grep -c '#tile-'); echo "libtiles $v step $k: tiles listed $tl"
      if [ "$tl" -gt 0 ]; then snap libtiles "$v-tiles-$k"; echo "$ui" | grep '#tile-' | cut -c1-200 | sed "s/^/libtiles $v tile: /"; break; fi
      sim-use swipe --from 233,560 --to 233,220 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2
    done
    sim-use swipe --from 233,560 --to 233,300 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap libtiles "$v-tiles-more"; sim-use ui --device "$UDID" 2>/dev/null | grep '#tile-' | cut -c1-200 | sed "s/^/libtiles $v tile-more: /"
    case "$v" in *book) for k in 1 2 3; do sim-use swipe --from 250,560 --to 250,120 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap libtiles "$v-left-scroll-$k"; sim-use ui --device "$UDID" 2>/dev/null | grep '#tile-' | cut -c1-200 | sed "s/^/libtiles $v left-$k: /"; done ;; esac
  done ;;
idxgame|idxgame-*) # Quinn (Max, #1153 bug-260): index-game/19449 (Dragon Ball: Xenoverse 2) game page, frame dump of the genre badge block against the first trailer row. idxgame-<std|ax5>-<closed|closedl|book|tabletop|openl|openp>; default std-openl ax5-openl (Open landscape is Terry's failing pose). Prints every element line with its frame on the first screen and after each of three scrolls, plus a still each.
  vs="std-openl ax5-openl"; case "$s" in idxgame-*) vs="${s#idxgame-}";; esac
  for v in $vs; do
    sz=UICTContentSizeCategoryL; case "$v" in ax5*) sz=$AX5;; esac
    ori=portrait; case "$v" in *closedl) ori=landscape;; esac
    launch -qaRoute index-game/19449 -qaOrientation $ori -UIPreferredContentSizeCategoryName $sz; sleep 8
    case "$v" in *book) fold 120 landscape-left || { echo "idxgame $v: FOLD FAILED"; continue; }; sleep 12 ;; *tabletop) fold 90 portrait || { echo "idxgame $v: FOLD FAILED"; continue; }; sleep 14 ;; *openl) fold 180 landscape-left || { echo "idxgame $v: FOLD FAILED"; continue; }; sleep 12 ;; *openp) fold 180 portrait || { echo "idxgame $v: FOLD FAILED"; continue; }; sleep 12 ;; esac
    for k in 0 1 2 3; do
      snap idxgame "$v-$k"; sim-use ui --device "$UDID" 2>/dev/null | cut -c1-170 | head -60 | sed "s/^/idxgame $v $k: /"
      sim-use swipe --from 300,640 --to 300,300 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2
    done
  done ;;
tabpanel) # Quinn (Theo bug-257 #1140): Tabletop game page scrolled down, a panel (tag explainer) opened then closed: reading position unchanged and qa-arrange epoch stays 0.
  launch -qaRoute gamepage/dawnwalker -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 8
  fold 90 portrait || exit 0; sleep 14
  for k in 1 2; do sim-use swipe --from 300,880 --to 300,560 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; done
  snap tabpanel 1-scrolled
  ui=$(sim-use ui --device "$UDID" 2>/dev/null); echo "tabpanel before: $(echo "$ui" | grep -o 'qa-arrange epoch=[0-9]*' | head -1)"; echo "$ui" | grep -E 'Button|Heading|StaticText' | cut -c1-130 | head -24 | sed 's/^/tabpanel before: /'
  tg=$(echo "$ui" | grep -E 'Button  "(Out on PS5|Likely on PS5|Reported|Official|PC update)' | head -1); echo "tabpanel tag: ${tg:-NONE}"
  [ -n "$tg" ] || { tg=$(echo "$ui" | grep -E '#rail.status' | head -1); echo "tabpanel fallback rail status element: ${tg:-NONE}"; }
  tx=$(echo "$tg" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $1+$3/2}'); ty=$(echo "$tg" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $2+$4/2}')
  [ -n "$tx" ] && { sim-use tap -x $tx -y $ty --device "$UDID" >/dev/null 2>&1; sleep 4; snap tabpanel 2-panel-open; pui=$(sim-use ui --device "$UDID" 2>/dev/null); echo "$pui" | grep -E 'Button|Heading|StaticText' | cut -c1-130 | head -30 | sed 's/^/tabpanel open: /'; cl=$(echo "$pui" | grep -E '#close |"Close"|"Done"|"Cancel"' | head -1); echo "tabpanel close: ${cl:-NONE}"
    cx=$(echo "$cl" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $1+$3/2}'); cy=$(echo "$cl" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x,' '    ' | awk '{printf "%d", $2+$4/2}')
    [ -n "$cx" ] || { cx=555; cy=526; echo "tabpanel: Close not listed, tapping 555,526"; }; sim-use tap -x $cx -y $cy --device "$UDID" >/dev/null 2>&1; sleep 5; } || echo "tabpanel: no tag to tap"
  snap tabpanel 3-after-close
  ui=$(sim-use ui --device "$UDID" 2>/dev/null); echo "tabpanel after: $(echo "$ui" | grep -o 'qa-arrange epoch=[0-9]*' | head -1)"; echo "$ui" | grep -E 'Button|Heading|StaticText' | cut -c1-130 | head -24 | sed 's/^/tabpanel after: /' ;;
pickkb|pickkb-*) # Max #1131: intro pick screen with the keyboard really up: tap the search box, shoot, print frames. pickkb-<pose>-<std|ax5>-<empty|selected> is one run (pose: closed closedl book tabletop open openl); several poses at once: pickkb with PICKKB_POSES etc is NOT supported, dispatch one name per variant (space list in scenarios works).
  pz=closed; sz=ax5; rt=empty; case "$s" in pickkb-*) IFS=- read -r _ pz sz rt <<<"$s";; esac
  case $sz in std) za=UICTContentSizeCategoryL;; ax3) za=UICTContentSizeCategoryAccessibilityL;; *) za=$AX5;; esac
  launch -qaRoute tour/pick/$rt -UIPreferredContentSizeCategoryName $za; sleep 8
  case $pz in closed) :;; closedl) fold 0 landscape-left || continue;; book) fold 120 landscape-left || continue;; tabletop) fold 90 portrait || continue;; open) fold 180 portrait || continue;; openl) fold 180 landscape-left || continue;; esac
  sleep 8; snap pickkb "$pz-$sz-$rt-1-before"
  sim-use tap "#tourPickSearch" --wait-timeout 5 --device "$UDID" >/dev/null 2>&1; sleep 6; snap pickkb "$pz-$sz-$rt-2-keyboard"
  echo "pickkb $pz $sz $rt: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'tourPickSearch|tourPickAdd|tourPickSkip|tile-' | cut -c1-110 | head -8 | tr '\n' '|')" ;;
tourseq) # Max #1131: Closed std, pick two games, tap Add, then stills at 6, 10 and 15 s: the first-update tip and Got it, never under an Added toast, the pose prompt only after the tip. Also prints the outline's toast/tip/prompt words at each time.
  launch -qaRoute tour/pick/selected -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 8; snap tourseq 0-pick
  sim-use tap "#tourPickAdd" --wait-timeout 5 --device "$UDID" >/dev/null 2>&1; t0=$(date +%s)
  for t in 6 10 15; do now=$(( $(date +%s) - t0 )); [ "$now" -lt "$t" ] && sleep $(( t - now )); snap tourseq "$t-s"
    echo "tourseq $t s: $(sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'Added|tourTipGotIt|poseTip|Got it|Undo' | cut -c1-100 | head -6 | tr '\n' '|')"; done ;;
tourtip) # Quinn: the 7 Days to Die Likely case. Closed std, pick two games, tap Add, then read the outline at once, 8 times, no stills in between (a still takes 20 s and the tip leaves by itself): prints #ps5Status and the tip words each time, then one still.
  launch -qaRoute tour/pick/selected -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 8; snap tourtip 0-pick
  sim-use tap "#tourPickAdd" --wait-timeout 5 --device "$UDID" >/dev/null 2>&1; t0=$(date +%s)
  for i in 1 2 3 4 5 6 7 8; do echo "tourtip @$(( $(date +%s) - t0 )) s: $(sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'ps5Status|newest|Got it|tourTipGotIt|Get alerts|Update ' | cut -c1-110 | head -6 | tr '\n' '|')"; done
  snap tourtip end ;;
tourfirst) # #1136: the first update page with the tour tip on several games: status line and tip words printed, one still each.
  for g in ${TOURFIRST_GAMES:-dawnwalker 7-days-to-die wukong bg3 control-resonant}; do
    launch -qaRoute tour/first/$g -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL; sleep 9; snap tourfirst "$g"
    echo "tourfirst $g: $(sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'ps5Status|newest|Got it' | cut -c1-120 | head -4 | tr '\n' '|')"
  done ;;
libbook|libbook-*) # #1134 (Nadia's condition): the Library tiles' captions in Book (120 landscape-left), whole words at the largest text. libbook-<std|ax5>; the left page is scrolled to its end in steps, one still each.
  sz=ax5; case "$s" in libbook-*) sz=${s#libbook-};; esac
  [ "$sz" = std ] && za=UICTContentSizeCategoryL || za=$AX5
  launch -qaRoute ${LIBBOOK_ROUTE:-library/playing} -UIPreferredContentSizeCategoryName $za; fold 120 landscape-left || continue; sleep 8; snap libbook "$sz-1-top"
  for k in 1 2 3; do sim-use swipe --from "220,560" --to "220,200" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap libbook "$sz-2-scroll$k"; done ;;
tabadd|tabadd-*) # bug-230 (#1125, Theo): Add with one game picked, keyboard up in Closed (0) or Open portrait (180), then FOLD INTO Tabletop (90 portrait): "Add 1 game" must be on screen in the lower half (minY >= 400 of 951). tabadd-<L|AX5>-<0|180> is one variant; tabadd is all four (a failed fold ends a scenario, so run them as separate names in one dispatch).
  vs="L:0 L:180 AX5:0 AX5:180"; case "$s" in tabadd-*) r=${s#tabadd-}; vs="${r%%-*}:${r#*-}";; esac
  for v in $vs; do
    zn=${v%%:*}; from=${v#*:}; [ "$zn" = AX5 ] && za=$AX5 || za=UICTContentSizeCategoryL
    launch -qaRoute add/picked/elden+ring -UIPreferredContentSizeCategoryName $za; sleep 8
    [ "$from" = 180 ] && { fold 180 portrait || continue; sleep 10; }
    snap tabadd "$zn-from$from-before"; echo "tabadd $zn from$from before: $(sim-use ui --device "$UDID" 2>/dev/null | grep -o 'addstate [^"]*' | head -1)"
    fold 90 portrait || continue; sleep 12; snap tabadd "$zn-from$from-tabletop"
    ui=$(sim-use ui --device "$UDID" 2>/dev/null)
    st=$(echo "$ui" | grep -o 'addstate [^"]*' | head -1); ln=$(echo "$ui" | grep -E 'Add 1 game' | head -1)
    echo "tabadd $zn from$from tabletop: $st | ADDLINE: ${ln:-NONE}"
    if [ -z "$ln" ]; then FAILED="$FAILED tabadd-nobutton:$zn-from$from"; else
      y=$(echo "$ln" | grep -o '([0-9.]*,[0-9.]* ' | tail -1 | tr -d '(' | cut -d, -f2 | cut -d. -f1)
      [ -n "$y" ] && [ "$y" -ge 400 ] || FAILED="$FAILED tabadd-notlower:$zn-from$from-y${y:-none}"
      # Iris (#1125): the bar must sit within 48 pt of the sheet's bottom edge (the Group "" frame at x=0), so no keyboard-sized gap under it.
      bb=$(echo "$ln" | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x' '   ' | awk '{split($1,a,","); printf "%d", a[2]+$3}')
      sb=$(echo "$ui" | grep -E 'Group  ""  \(0,' | head -1 | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr '()x' '   ' | awk '{split($1,a,","); printf "%d", a[2]+$3}')
      echo "tabadd $zn from$from sheetbottom=${sb:-none} barbottom=${bb:-none} gap=$(( ${sb:-0} - ${bb:-0} ))"
      { [ -n "$sb" ] && [ -n "$bb" ] && [ $(( sb - bb )) -le 48 ]; } || FAILED="$FAILED tabadd-bargap:$zn-from$from-gap$(( ${sb:-0} - ${bb:-0} ))"; fi
  done ;;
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
