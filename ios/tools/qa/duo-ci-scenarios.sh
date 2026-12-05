#!/usr/bin/env bash
# Quinn's five cloud runs on a booted, app-installed iPhone Duo (hosted runner or Mac). Needs sim-use.
#   ios/tools/qa/duo-ci-scenarios.sh UDID OUTDIR [scenario ...]    (default: all)   scenarios: bug090 reported744 readtime tour libplace listplace noart headerart continuity trailer closedax5 schemes video axchips deckwide plusend switchax switchtt rails heroswipe herolong removemenu lane fullscreen blocked tour notify companion fsxctest foldfails
# Pose sweeps shoot the fold poses first and the cover display last (tourgate, welcomegate): a landscape launch on the cover left later folds stuck.
# Every step saves <sha>-<scenario>-<step>-<display>-shot.png and -ui.txt (outline with frames, ids and the pose line).
set -uo pipefail
UDID=$1; OUT=$2; shift 2; FAILED=""; SCEN=${*:-continuity trailer closedax5 schemes video}
SHA=$(git rev-parse --short HEAD 2>/dev/null || echo nosha); B=co.codeconnectors.playscribe; mkdir -p "$OUT"
AX5=UICTContentSizeCategoryAccessibilityXXXL
# Rotate first, fold second, then check the active display matches the angle (inner for any open angle, outer for 0); redo once if not.
fold() {
  for try in 1 2 3; do
    sim-use ios rotate "${2:-portrait}" --device "$UDID" >/dev/null 2>&1; sim-use ios fold "$1" --device "$UDID" >/dev/null 2>&1; sleep 5
    local d o; read -r d o <<<"$(sim-use ios fold --json --device "$UDID" 2>/dev/null | python3 -c 'import json,sys;a=json.load(sys.stdin)["data"]["posture"]["activeDisplay"];print(a["id"],a["orientation"])' 2>/dev/null || echo "1 ?")"
    # inner display must also report the requested orientation (portrait above 0 deg is Tabletop below 140, landscape is Book)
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
  sim-use ui --device "$UDID" > "$f-ui.txt" 2>&1; echo "$f: $(head -1 "$f-ui.txt" | cut -c1-80) | $(grep -o 'pose: [a-z]*[^"]*' "$f-ui.txt" | head -1)"; }
launch() { xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; fold 0 portrait; case " $* " in *" -qaOrientation "*) TURNED=1;; *) TURNED=0;; esac
  xcrun simctl launch "$UDID" $B "$@" >/dev/null; LAUNCHED="$*"; sleep 8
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
for s in $SCEN; do echo "##### $s"; case $s in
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
  H=$(sim-use ui --device "$UDID" 2>/dev/null | head -1 | sed -E 's/.* ([0-9]+)x([0-9]+) .*/\2/')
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
    if [ "$o" = portrait ]; then scroll_end 300,900 300,520 "a$a-$o"; else scroll_end 300,560 300,200 "a$a-$o"; fi; snap tt "a$a-$o-$([ "${TT_AX5:-no}" = yes ] && echo ax5 || echo std)-end"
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
      sim-use ui --device "$UDID" 2>/dev/null | grep -q 'Monster Train 2' && { for k in 1 2; do sim-use swipe --from "$1" --to "$2" --duration 0.3 --device "$UDID" >/dev/null 2>&1; sleep 1; done; break; }
      sim-use swipe --from "$1" --to "$2" --duration 0.3 --device "$UDID" >/dev/null 2>&1; sleep 1
    done; echo "to plus ($3): $i swipes; $(sim-use ui --device "$UDID" 2>/dev/null | head -1)"; }
  plus() { snap plusend "$1"; echo "plus titles $1: $(grep -E 'Tomb Raider|Dead Island|Monster Train' "$OUT/$SHA-plusend-$1-$( [ "$(did)" = 3 ] && echo inner || echo outer)-ui.txt" | sed -E 's/^ *@[0-9]+ +//' | cut -c1-70 | tr '\n' ';')"; }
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
browser) # s-07-in-app-browser plumbing (off by default; -inAppBrowser YES): Companion's Map row opens the in-app sheet. Closed, Open, Book, std and AX5
  tapRow() { local f; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Map on MapGenie' | head -1 | grep -o '([0-9.]*,[0-9.]* [0-9.]*x[0-9.]*)' | tail -1 | tr -d '()' | tr ',x' '  ')
    local x y w h; read -r x y w h <<<"$f"; [ -n "${x:-}" ] || { echo "browser: Map row not found"; return; }
    sim-use tap -x $(python3 -c "print(int($x+$w/2))") -y $(python3 -c "print(int($y+$h/2))") --device "$UDID" >/dev/null 2>&1; sleep 6; }
  for size in large accessibility-extra-extra-extra-large; do
    xcrun simctl ui "$UDID" content_size $size; [ $size = large ] && tag=std || tag=ax5
    fold 0 landscape-left; sleep 2; fold 0 portrait; sleep 2
    launch -qaRoute gamepage/dawnwalker/companion -qaCompanionLinks YES -inAppBrowser YES; sleep 4
    scroll_end 233,560 233,160 browser-$tag; tapRow; snap browser 1-closed-sheet-$tag
    # Inner poses: fold first, then open the sheet with the route (the row tap found nothing on the inner display, 16a3791).
    launch -qaRoute browser; fold 180 landscape-left; sleep 6; snap browser 2-flat-sheet-$tag
    launch -qaRoute browser; fold 90 landscape-left; sleep 6; snap browser 3-book-sheet-$tag
  done
  # Off (the default): the same tap leaves the app for the system browser, as today.
  xcrun simctl ui "$UDID" content_size large
  launch -qaRoute gamepage/dawnwalker/companion -qaCompanionLinks YES; sleep 4; scroll_end 233,560 233,160 browser-off; tapRow; snap browser 4-closed-off
  fold 0 portrait ;;
tourgate-std|tourgate-ax5) # 0.6.0 gate: Settings > Replay tour in all six poses (welcome, step 1, step 2, Done), then Skip tour. Fold poses first, cover display last: a landscape launch on the cover left the next folds stuck in the beta 8 gate. The Settings panel is not at the cover display's x, so scroll inside it
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 1
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; return 0; }
  drag7() { local f x y w h cx; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep 'Tour, step' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 0
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}; cx=$(( ${x%.*} + ${w%.*} / 2 ))
    sim-use swipe --from "$cx,$((${y%.*} + ${h%.*} + 150))" --to "$cx,$((${y%.*} + ${h%.*} + 10))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap tourgate "$1"; }
  gate2() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    for i in $(seq 1 24); do
      tapId replayTour && sim-use ui --device "$UDID" 2>/dev/null | grep -qE "Tour, step|tourWelcome" && break
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      pf=$(echo "$ui" | grep -E '"Settings"|Pause all' | head -2 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()' | tail -1)
      hf=$(echo "$ui" | grep 'Heading  "Settings"' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()')
      H=$(echo "$ui" | head -1 | sed -E 's/.* [0-9]+x([0-9]+) .*/\1/'); W=$(echo "$ui" | head -1 | sed -E 's/.* ([0-9]+)x[0-9]+ .*/\1/')
      if [ -n "$pf" ]; then px=${pf%%,*}; pw=${pf#* }; pw=${pw%%x*}; cx=$(( ${px%.*} + ${pw%.*} / 2 )); else cx=$((${W:-400} / 2)); fi
      hy=${hf#*,}; hy=${hy%% *}; [ -z "$hy" ] && hy=60
      sim-use swipe --from "$cx,$((H - 40))" --to "$cx,$((${hy%.*} + 150))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    # the replay may open the welcome first: shoot it, then Take the tour
    if sim-use ui --device "$UDID" 2>/dev/null | grep -q "tourWelcome"; then
      sleep 2; snap tourgate "$name-0-welcome"
      sim-use tap --label "Take the tour" --device "$UDID" >/dev/null 2>&1; sleep 4
    fi
    sleep 3; snap tourgate "$name-1"
    drag7 "$name-1drag"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate "$name-2"
    drag7 "$name-2drag"
    sim-use tap --label "Done" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate "$name-3-done"; }
  skipgate() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    for i in $(seq 1 24); do
      tapId replayTour && sim-use ui --device "$UDID" 2>/dev/null | grep -qE "Tour, step|tourWelcome" && break
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      pf=$(echo "$ui" | grep -E '"Settings"|Pause all' | head -2 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()' | tail -1)
      hf=$(echo "$ui" | grep 'Heading  "Settings"' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()')
      H=$(echo "$ui" | head -1 | sed -E 's/.* [0-9]+x([0-9]+) .*/\1/'); W=$(echo "$ui" | head -1 | sed -E 's/.* ([0-9]+)x[0-9]+ .*/\1/')
      if [ -n "$pf" ]; then px=${pf%%,*}; pw=${pf#* }; pw=${pw%%x*}; cx=$(( ${px%.*} + ${pw%.*} / 2 )); else cx=$((${W:-400} / 2)); fi
      hy=${hf#*,}; hy=${hy%% *}; [ -z "$hy" ] && hy=60
      sim-use swipe --from "$cx,$((H - 40))" --to "$cx,$((${hy%.*} + 150))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    sleep 3
    if sim-use ui --device "$UDID" 2>/dev/null | grep -q "tourWelcome"; then sim-use tap --label "Skip" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate "$name-skip-welcome"
    else sim-use tap --label "Skip tour" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate "$name-skip-tour"; fi; }
  if [ "$s" = tourgate-ax5 ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else TOURARGS=""; z=std; fi
  # Fold poses first, the cover display's two last: nothing a cover launch left behind can then reach a fold.
  gate2 "$z-book" 90 landscape-left
  gate2 "$z-open-landscape" 180 landscape-left
  gate2 "$z-tabletop" 120 portrait
  gate2 "$z-open-portrait" 180 portrait
  TOURARGS="$TOURARGS -qaOrientation landscape" gate2 "$z-closed-landscape"
  gate2 "$z-closed-portrait"
  skipgate "$z-tabletop" 120 portrait
  skipgate "$z-closed-portrait" ;;
welcomegate-std|welcomegate-ax5) # 0.6.0 gate: the first-run welcome card (tour/welcome) in six poses, then Skip. Fold poses first, with a settle before each fold.
  if [ "$s" = welcomegate-ax5 ]; then ex="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else ex=""; z=std; fi
  launch -qaRoute tour/welcome $ex; fold 90 landscape-left; sleep 4; snap welcomegate $z-book
  launch -qaRoute tour/welcome $ex; fold 180 landscape-left; sleep 4; snap welcomegate $z-open-landscape
  launch -qaRoute tour/welcome $ex; fold 120 portrait; sleep 4; snap welcomegate $z-tabletop
  launch -qaRoute tour/welcome $ex; fold 180 portrait; sleep 4; snap welcomegate $z-open-portrait
  sim-use tap --label "Skip" --device "$UDID" >/dev/null 2>&1; sleep 4; snap welcomegate $z-open-portrait-after-skip
  launch -qaRoute tour/welcome $ex -qaOrientation landscape; sleep 4; snap welcomegate $z-closed-landscape
  launch -qaRoute tour/welcome $ex; sleep 4; snap welcomegate $z-closed-portrait ;;
sorts-std|sorts-ax5|sorts-dark) # s-07-library-sorts (#793): the "Sorted by" button above the tiles in six poses, the default, sort/added and Upcoming; sort/released in two poses; the Tabletop sort menu (items must sit below the division).
  ex=""; z=std; mode=light
  if [ "$s" = sorts-ax5 ]; then ex="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; fi
  if [ "$s" = sorts-dark ]; then xcrun simctl ui "$UDID" appearance dark; z=dark; mode=dark; fi
  poses="0:portrait:cp 0:landscape-left:cl 90:landscape-left:book 180:landscape-left:ol 90:portrait:tt 180:portrait:op"
  [ $mode = dark ] && poses="0:portrait:cp 180:landscape-left:ol 90:portrait:tt"
  for r in library/playing sort/added library/upcoming; do
    for pz in $poses; do IFS=: read -r ang ori pn <<<"$pz"
      launch -qaRoute $r $ex
      if [ "$ang" != 0 ] || [ "$ori" != portrait ]; then fold $ang $ori; fi; sleep 3
      snap sorts "$z-${r//\//-}-$pn"
      # Tabletop: open the sort menu and report every item frame against the division (the fold, in the pose line).
      if [ "$pn" = tt ] && [ "$r" = library/playing ]; then
        sim-use tap --label "Sorted by" --device "$UDID" >/dev/null 2>&1 || sim-use tap --id "sortMenu" --device "$UDID" >/dev/null 2>&1; sleep 2
        snap sorts "$z-menu-tt"
        echo "sorts menu tt: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'pose:|MenuItem|Button +\"(Recently|Date added|Release|Name)' | cut -c1-140 | tr '\n' ';')"
      fi
    done
  done
  if [ $mode != dark ]; then
    for pz in "0:portrait:cp" "180:landscape-left:ol"; do IFS=: read -r ang ori pn <<<"$pz"
      launch -qaRoute sort/released $ex; if [ "$ang" != 0 ]; then fold $ang $ori; fi; sleep 3; snap sorts "$z-sort-released-$pn"
    done
  fi
  xcrun simctl ui "$UDID" appearance light ;;
sortsz) # #793 head 8172d47 (Iris): AX5 tile date lines in sort/added and sort/released, Book and Closed portrait; the date line must wrap with the year, no ellipsis.
  for r in sort/added sort/released; do
    for pz in "0:portrait:cp" "90:landscape-left:book"; do IFS=: read -r ang ori pn <<<"$pz"
      launch -qaRoute $r -UIPreferredContentSizeCategoryName $AX5
      if [ "$ang" != 0 ]; then fold $ang $ori; fi; sleep 3; snap sortsz "ax5-${r//\//-}-$pn"
      echo "sortsz $r $pn: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E '…|\.\.\.' | cut -c1-110 | head -5 | tr '\n' ';')"
    done
  done ;;
sortsz2) # #793 (1ee2fcf): AX5 tile date lines in sort/added and sort/released, scrolled to the tiles; Closed portrait first (so the device is upright), then Book.
  for pz in "0:portrait:cp:230,700:230,250" "90:landscape-left:book:680,600:680,200"; do IFS=: read -r ang ori pn a b <<<"$pz"
    for r in sort/added sort/released; do
      launch -qaRoute $r -UIPreferredContentSizeCategoryName $AX5
      if [ "$ang" != 0 ]; then fold $ang $ori; fi; sleep 3; snap sortsz2 "ax5-${r//\//-}-$pn-top"
      sim-use swipe --from $a --to $b --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap sortsz2 "ax5-${r//\//-}-$pn-scrolled"
      sim-use swipe --from $a --to $b --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap sortsz2 "ax5-${r//\//-}-$pn-scrolled2"
    done
  done ;;
bug096-std|bug096-ax5) # bug-096 (#797): the sort choices in Tabletop open as a list in the page below the division (every row y > 414, Name reachable by scroll); Book and Open keep the system menu.
  ex=""; z=std; if [ "$s" = bug096-ax5 ]; then ex="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; fi
  launch -qaRoute library/playing $ex; fold 90 portrait; sleep 3; snap bug096 "$z-tt-closed"
  sim-use tap --label "Sorted by" --device "$UDID" >/dev/null 2>&1; sleep 2; snap bug096 "$z-tt-list"
  echo "bug096 $z tt list: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'pose:|Recently|Date added|Release date|Button +"Name"' | cut -c1-140 | tr '\n' ';')"
  sim-use swipe --from 300,800 --to 300,350 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap bug096 "$z-tt-list-scrolled"
  echo "bug096 $z tt scrolled: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Recently|Date added|Release date|Button +"Name"' | cut -c1-140 | tr '\n' ';')"
  sim-use tap --label "Name" --device "$UDID" >/dev/null 2>&1; sleep 2; snap bug096 "$z-tt-picked-name"
  echo "bug096 $z tt after Name: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Sorted by' | cut -c1-140 | tr '\n' ';')"
  if [ $z = ax5 ]; then
    for pz in "90:landscape-left:book" "180:landscape-left:ol"; do IFS=: read -r ang ori pn <<<"$pz"
      launch -qaRoute library/playing $ex; fold $ang $ori; sleep 3
      sim-use tap --label "Sorted by" --device "$UDID" >/dev/null 2>&1; sleep 2; snap bug096 "$z-$pn-menu"
    done
  fi ;;
genre798) # #798 (s-08 genre filter): Closed portrait with a genre, Book AX5 sort Date added + RPG, Tabletop with the Genre list open, the game-page genre capsule. Needs the live feed for genre data.
  G="Role-playing+(RPG)"
  launch -qaRoute genre/$G; sleep 10; snap genre798 std-cp-rpg
  echo "genre798 cp: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Genre|Sorted by|No .* games|Show all' | cut -c1-140 | tr '\n' ';')"
  launch -qaRoute genre/$G/added -UIPreferredContentSizeCategoryName $AX5; fold 90 landscape-left; sleep 12; snap genre798 ax5-book-rpg-added
  echo "genre798 book: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Genre|Sorted by|No .* games|Show all' | cut -c1-140 | tr '\n' ';')"
  launch -qaRoute genre/$G; fold 90 portrait; sleep 12; snap genre798 std-tt-rpg
  sim-use tap --label "Genre" --device "$UDID" >/dev/null 2>&1; sleep 2; snap genre798 std-tt-genre-list
  echo "genre798 tt list: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'pose:|All genres|Genre|Role|Action|Adventure' | cut -c1-140 | tr '\n' ';')"
  launch -qaRoute genre/$G -UIPreferredContentSizeCategoryName $AX5; fold 90 portrait; sleep 12
  sim-use tap --label "Genre" --device "$UDID" >/dev/null 2>&1; sleep 2; snap genre798 ax5-tt-genre-list
  echo "genre798 ax5 tt list: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'pose:|All genres|Genre|Role' | cut -c1-140 | tr '\n' ';')"
  launch -qaRoute gamepage/dawnwalker; sleep 12; snap genre798 std-cp-gamepage
  echo "genre798 page: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Shows your' | cut -c1-140 | tr '\n' ';')"
  sim-use tap --label "Shows your" --device "$UDID" >/dev/null 2>&1; sleep 4; snap genre798 std-cp-after-capsule
  echo "genre798 after capsule: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Genre|Sorted by|Playing' | cut -c1-140 | tr '\n' ';')" ;;
genre798b) # #798 extras for Iris: dark Closed portrait with a genre, game-page capsule row at AX5 and in Tabletop, empty state attempt (a genre no game has).
  G="Role-playing+(RPG)"
  xcrun simctl ui "$UDID" appearance dark
  launch -qaRoute genre/$G; sleep 10; snap genre798b dark-cp-rpg
  xcrun simctl ui "$UDID" appearance light
  launch -qaRoute gamepage/dawnwalker -UIPreferredContentSizeCategoryName $AX5; sleep 12; snap genre798b ax5-cp-gamepage
  echo "genre798b ax5 page: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Shows your' | cut -c1-140 | tr '\n' ';')"
  launch -qaRoute gamepage/dawnwalker; fold 90 portrait; sleep 12; snap genre798b std-tt-gamepage
  echo "genre798b tt page: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'pose:|Shows your' | cut -c1-140 | tr '\n' ';')"
  launch -qaRoute genre/Zzz+Nothing; sleep 4; snap genre798b std-cp-nogenre
  echo "genre798b nogenre: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Genre|No .* games|Show all' | cut -c1-140 | tr '\n' ';')" ;;
genre798c) # #798: the game-page genre capsules sit in the About section below the fold; scroll to them (cp std, cp AX5, Tabletop), shoot, tap one.
  for cfg in "std:cp:0:portrait:300,800:300,350" "ax5:cp:0:portrait:230,700:230,250" "std:tt:90:portrait:300,880:300,600"; do IFS=: read -r z pn ang ori a b <<<"$cfg"
    ex=""; [ $z = ax5 ] && ex="-UIPreferredContentSizeCategoryName $AX5"
    launch -qaRoute gamepage/dawnwalker $ex; if [ "$ang" != 0 ]; then fold $ang $ori; fi; sleep 10
    for i in 1 2 3 4 5 6 7 8 9 10; do
      if sim-use ui --device "$UDID" 2>/dev/null | grep -q 'Shows your'; then break; fi
      sim-use swipe --from $a --to $b --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2
    done
    snap genre798c "$z-$pn-capsules"
    echo "genre798c $z $pn after $i swipes: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'pose:|Shows your' | cut -c1-150 | tr '\n' ';')"
    if [ $z = std ] && [ $pn = cp ]; then
      sim-use tap --label "Shows your" --device "$UDID" >/dev/null 2>&1; sleep 4; snap genre798c std-cp-after-tap
      echo "genre798c after tap: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Genre|Sorted by' | cut -c1-140 | tr '\n' ';')"
    fi
  done ;;
genre798d) # #798 follow-up: capsule tap by coordinates (label tap did not navigate), AX5 Tabletop Genre list scrolled, Book AX5 left column scrolled to the Genre control.
  launch -qaRoute gamepage/dawnwalker; sleep 10
  for i in 1 2 3 4 5 6; do sim-use ui --device "$UDID" 2>/dev/null | grep -q 'Shows your' && break; sim-use swipe --from 300,800 --to 300,350 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; done
  L=$(sim-use ui --device "$UDID" 2>/dev/null | grep -F '#genreLink-Role-playing' | head -1); echo "genre798d capsule: $L"
  XY=$(echo "$L" | python3 -c 'import re,sys;m=re.search(r"\((\d+),(\d+) (\d+)x(\d+)\)",sys.stdin.read());print(f"{int(m[1])+int(m[3])//2},{int(m[2])+int(m[4])//2}" if m else "")')
  echo "genre798d tap by id: $(sim-use tap --id 'genreLink-Role-playing (RPG)' --device "$UDID" 2>&1 | head -1)"; sleep 4; snap genre798d std-cp-after-capsule-tap-id
  echo "genre798d after id tap: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Genre|Sorted by|genreLink' | cut -c1-140 | tr '\n' ';')"
  echo "genre798d tap at $XY"; [ -n "$XY" ] && sim-use tap -x ${XY%,*} -y ${XY#*,} --device "$UDID" >/dev/null 2>&1; sleep 4; snap genre798d std-cp-after-capsule-tap
  echo "genre798d after: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Genre|Sorted by|Library' | cut -c1-140 | tr '\n' ';')"
  launch -qaRoute genre/Role-playing+\(RPG\)/added -UIPreferredContentSizeCategoryName $AX5; fold 90 portrait; sleep 12
  sim-use tap --label "Genre" --device "$UDID" >/dev/null 2>&1; sleep 2
  for i in 0 1 2 3; do
    snap genre798d "ax5-tt-list-step$i"
    echo "genre798d ax5 tt step$i: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Genre|All genres|Adventure|Hack|Role' | cut -c1-120 | tr '\n' ';')"
    sim-use swipe --from 300,900 --to 300,640 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2
  done
  launch -qaRoute genre/Role-playing+\(RPG\)/added -UIPreferredContentSizeCategoryName $AX5; fold 90 landscape-left; sleep 12
  for i in 0 1 2; do
    snap genre798d "ax5-book-left-step$i"
    echo "genre798d book step$i: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Genre|Sorted by' | cut -c1-120 | tr '\n' ';')"
    sim-use swipe --from 400,1000 --to 400,500 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2
  done ;;
genre798e) # #798 ce1568b: Tabletop game page lower half at the TOP (capsules sit under the title), std and AX5, then a tap by id on the capsule.
  for z in std ax5; do ex=""; [ $z = ax5 ] && ex="-UIPreferredContentSizeCategoryName $AX5"
    launch -qaRoute gamepage/dawnwalker $ex; fold 90 portrait; sleep 15
    snap genre798e "$z-tt-page-top"
    echo "genre798e $z tt: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'pose:|genreLink' | cut -c1-170 | tr '\n' ';')"
    if [ $z = std ]; then
      echo "genre798e tt tap by id: $(sim-use tap --id 'genreLink-Role-playing (RPG)' --device "$UDID" 2>&1 | head -1)"; sleep 4; snap genre798e std-tt-after-tap
      echo "genre798e tt after: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'pose:|Genre|Sorted by' | cut -c1-140 | tr '\n' ';')"
    fi
  done ;;
opened24) # v0.7.0-beta.1 gate: opened games across coverage states (same list as beta 8), Closed portrait std, AX5 for two; logs each page's first update row and any address or handle in the outline.
  for g in overwatch madison-164243 drova-forsaken-kin-141490 gta5 re-village dragon-age-the-veilguard-30208 re4 roblox path-of-exile god-of-war-19560 the-last-of-us-part-i-204350 cyberpunk-2077 wolverine stray-110248 tunic-23733 dawnwalker; do
    launch -qaRoute gamepage/$g; sleep 6; snap opened24 $g-std
    U=$(sim-use ui --device "$UDID" 2>/dev/null)
    echo "opened24 $g: $(echo "$U" | grep -E 'Out on PS5|Reported as|No patch notes|No PS5|Not planned|Announced|Checked' | cut -c1-130 | head -4 | tr '\n' ';')"
    echo "opened24 $g addr: $(echo "$U" | grep -ciE 'https?://|www\.|\.com|@[a-z0-9_]+')"
  done
  for g in path-of-exile re4; do launch -qaRoute gamepage/$g -UIPreferredContentSizeCategoryName $AX5; sleep 6; snap opened24 $g-ax5; done
  launch -qaRoute index-game/142391; sleep 6; snap opened24 index-142391-std ;;
notes801-std|notes801-ax5) # #801 (notes alert copy): no-notes-update new and old, and the Settings notifications footer, in six poses.
  ex=""; z=std; if [ "$s" = notes801-ax5 ]; then ex="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; fi
  for r in no-notes-update/dawnwalker no-notes-update/dawnwalker/old settings; do rn=${r//\//-}
    for pz in "0:portrait:cp" "90:landscape-left:book" "180:landscape-left:ol" "90:portrait:tt" "180:portrait:op"; do IFS=: read -r ang ori pn <<<"$pz"
      launch -qaRoute $r $ex; if [ "$ang" != 0 ]; then fold $ang $ori; fi; sleep 8
      if [ $r = settings ]; then for i in 1 2 3 4 5 6 7 8; do sim-use ui --device "$UDID" 2>/dev/null | grep -q 'one alert when' && break; sim-use swipe --from 300,800 --to 300,300 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1; done; fi
      snap notes801 "$z-$rn-$pn"
      echo "notes801 $z $rn $pn: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'pose:|No patch notes|one alert' | cut -c1-200 | tr '\n' ';')"
    done
    launch -qaRoute $r $ex -qaOrientation landscape; sleep 8; snap notes801 "$z-$rn-cl"
  done ;;
gate9) # v0.7.0-beta.1 What to Test checks 2, 5 and 1 by real taps: sort persists across a full relaunch; adding a game shows "Looking for PS5 updates"; Date added by tap.
  launch -qaRoute library/playing; sleep 6; snap gate9 1-library
  sim-use tap --label "Sorted by" --device "$UDID" >/dev/null 2>&1; sleep 2; snap gate9 2-menu
  sim-use tap --label "Date added" --device "$UDID" >/dev/null 2>&1; sleep 3; snap gate9 3-date-added
  echo "gate9 after pick: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Sorted by' | cut -c1-160 | tr '\n' ';')"
  xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; sleep 2; xcrun simctl launch "$UDID" $B >/dev/null; sleep 12; snap gate9 4-relaunched
  echo "gate9 after relaunch: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Sorted by' | cut -c1-160 | tr '\n' ';')"
  launch -qaRoute add-via-search/135400/library; for i in 1 2 3 4; do sleep 3; snap gate9 5-add-$i; echo "gate9 add $i: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Looking for|No patch notes|Minecraft' | cut -c1-140 | head -3 | tr '\n' ';')"; done ;;
land803) # #803 Closed landscape Library: std and AX5, All/Owned/Watching chips scrolled, the sort list opened, a game page back; then Closed portrait and Book unchanged.
  for z in std ax5; do ex=""; [ $z = ax5 ] && ex="-UIPreferredContentSizeCategoryName $AX5"
    launch -qaRoute library/playing $ex -qaOrientation landscape; sleep 8; snap land803 $z-cl-top
    echo "land803 $z cl: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'pose:|Sorted by|Genre|Watching|Owned|Checked|tile-' | cut -c1-150 | head -9 | tr '\n' ';')"
    sim-use tap --label "Sorted by" --device "$UDID" >/dev/null 2>&1; sleep 2; snap land803 $z-cl-sort-open
    sim-use swipe --from 400,300 --to 400,100 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap land803 $z-cl-scrolled
  done
  for z in std ax5; do ex=""; [ $z = ax5 ] && ex="-UIPreferredContentSizeCategoryName $AX5"
    launch -qaRoute library/playing $ex; sleep 6; snap land803 $z-cp
    launch -qaRoute library/playing $ex; fold 90 landscape-left; sleep 6; snap land803 $z-book
  done ;;
bug096b) # bug-096 (#797) AX5 Tabletop: open the sort list, then small finger scrolls inside the lower half; each step is shot and dumped right away so the picture and the frames agree.
  ex="-UIPreferredContentSizeCategoryName $AX5"
  launch -qaRoute library/playing $ex; fold 90 portrait; sleep 3
  sim-use tap --label "Sorted by" --device "$UDID" >/dev/null 2>&1; sleep 2
  for i in 0 1 2 3; do
    snap bug096b "ax5-tt-step$i"
    echo "bug096b step$i: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Sorted by|librarySortItem' | cut -c1-110 | tr '\n' ';')"
    sim-use swipe --from 300,900 --to 300,640 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2
  done
  sim-use tap --id "librarySortItem-name" --device "$UDID" >/dev/null 2>&1; sleep 2; snap bug096b ax5-tt-picked
  echo "bug096b after Name: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Sorted by' | cut -c1-110 | tr '\n' ';')" ;;
sortsx) # #793 additions from Iris: one tile per sort (date line), the sort menu open with its checkmark, and the AX5 capsule in Book, light and dark.
  for r in sort/updated sort/added sort/released sort/name; do launch -qaRoute $r; sleep 2; snap sortsx "std-${r//\//-}-cp"; done
  launch -qaRoute library/playing; sim-use tap --label "Sorted by" --device "$UDID" >/dev/null 2>&1; sleep 2; snap sortsx std-menu-cp
  echo "sortsx menu cp: $(sim-use ui --device "$UDID" 2>/dev/null | grep -iE 'Recently|Date added|Release|Name|checkmark' | cut -c1-120 | tr '\n' ';')"
  for ap in light dark; do
    xcrun simctl ui "$UDID" appearance $ap
    launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $AX5; fold 90 landscape-left; sleep 3; snap sortsx "ax5-$ap-book"
    sim-use tap --label "Sorted by" --device "$UDID" >/dev/null 2>&1; sleep 2; snap sortsx "ax5-$ap-book-menu"
  done
  xcrun simctl ui "$UDID" appearance light ;;
sortsy-upc) # #793: Upcoming in Open landscape and Open portrait at standard text (the page sat 26 and 83 pt left of the screen); shot at 3 s and again at 9 s, to tell a settle from a real offset.
  for pz in "180:landscape-left:ol" "180:portrait:op"; do IFS=: read -r ang ori pn <<<"$pz"
    launch -qaRoute library/upcoming; fold $ang $ori; sleep 3; snap sortsy upc-$pn-3s; sleep 6; snap sortsy upc-$pn-9s
    echo "sortsy $pn: $(sim-use ui --device "$UDID" 2>/dev/null | grep -E 'Heading +"Library' | cut -c1-80)"
  done ;;
sortsy-cap) # #793 (Iris): the "Sorted by" capsule at AX5 in Book, light and dark, scrolled to it, and its menu open.
  for ap in light dark; do
    xcrun simctl ui "$UDID" appearance $ap
    launch -qaRoute library/playing -UIPreferredContentSizeCategoryName $AX5; fold 90 landscape-left; sleep 3; snap sortsy "ax5-$ap-book-top"
    sim-use swipe --from 230,500 --to 230,200 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap sortsy "ax5-$ap-book-scrolled"
    sim-use tap --label "Sorted by" --device "$UDID" >/dev/null 2>&1; sleep 2; snap sortsy "ax5-$ap-book-menu"
  done
  xcrun simctl ui "$UDID" appearance light ;;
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
video) # row 9: hinge sweep recording with frame timing
  launch -qaRoute library/playing; fold 180 landscape-left
  sim-use record-video --device "$UDID" --fps 60 --output "$OUT/$SHA-video-sweep.mp4" >/dev/null 2>&1 & rp=$!
  sleep 3; for a in 180 170 160 150 140 130 120 110 100 90 80 70 60 70 80 90 100 110 120 130 140 150 160 170 180; do sim-use ios fold $a --device "$UDID" >/dev/null 2>&1; sleep 1.5; done
  sleep 2; kill -INT $rp 2>/dev/null; wait $rp 2>/dev/null
  if command -v ffprobe >/dev/null; then ffprobe -v error -select_streams v -show_entries frame=pts_time -of csv=p=0 "$OUT/$SHA-video-sweep.mp4" \
    | python3 -c 'import sys;t=[float(x) for x in sys.stdin if x.strip()];g=[(b-a)*1000 for a,b in zip(t,t[1:])];print("frames",len(t),"(frames are emitted only when the screen changes: gaps are NOT hitches; row 9 needs the app frame log) max gap ms",round(max(g),1) if g else 0,"gaps>100ms",sum(x>100 for x in g))' | tee "$OUT/$SHA-video-frame-gaps.txt"; fi ;;
esac; done
[ -z "${FAILED:-}" ] || { echo "FAILED:$FAILED"; exit 1; }
