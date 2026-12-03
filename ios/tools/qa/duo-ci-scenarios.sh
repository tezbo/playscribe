#!/usr/bin/env bash
# Quinn's five cloud runs on a booted, app-installed iPhone Duo (hosted runner or Mac). Needs sim-use.
#   ios/tools/qa/duo-ci-scenarios.sh UDID OUTDIR [scenario ...]    (default: all)   scenarios: libplace listplace noart headerart continuity trailer closedax5 schemes video axchips deckwide plusend switchax switchtt rails heroswipe herolong removemenu lane fullscreen blocked tour notify companion fsxctest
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
  done; }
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
  xcrun simctl io "$UDID" screenshot --display=$d "$f-shot.png" >/dev/null 2>&1
  sim-use ui --device "$UDID" > "$f-ui.txt" 2>&1; echo "$f: $(head -1 "$f-ui.txt" | cut -c1-80) | $(grep -o 'pose: [a-z]*[^"]*' "$f-ui.txt" | head -1)"; }
launch() { xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; fold 0 portrait; xcrun simctl launch "$UDID" $B "$@" >/dev/null; sleep 8; }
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
  launch -qaRoute "${TT_ROUTE:-library/playing}" -qaOverlay YES "${extra[@]}"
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
backbook) # #718 hand run of UnfoldBackTests.testBackSurvivesUnfoldToBook: a game page open in Closed, unfold to Book (110 deg) and Open landscape, Back once on the rail
  launch -qaRoute gamepage/dawnwalker; snap backbook 1-closed
  fold 110 landscape-left; sleep 5; snap backbook 2-book
  fold 180 landscape-left; sleep 5; snap backbook 3-open-landscape
  fold 0 portrait; sleep 3; snap backbook 4-closed-again ;;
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
opened23) # beta 8 gate: opened games across coverage states, Closed portrait std, gamepage route
  for g in overwatch madison-164243 drova-forsaken-kin-141490 gta5 re-village dragon-age-the-veilguard-30208 re4 roblox path-of-exile god-of-war-19560 the-last-of-us-part-i-204350 cyberpunk-2077 wolverine stray-110248 tunic-23733; do
    launch -qaRoute gamepage/$g; sleep 5; snap opened23 $g-std
  done
  launch -qaRoute gamepage/path-of-exile -UIPreferredContentSizeCategoryName $AX5; sleep 5; snap opened23 path-of-exile-ax5
  launch -qaRoute gamepage/re4 -UIPreferredContentSizeCategoryName $AX5; sleep 5; snap opened23 re4-ax5
  launch -qaRoute index-game/142391; sleep 6; snap opened23 index-142391-std ;;
welcome10-std|welcome10-ax5) # beta 8 gate: the first-run welcome card in six poses, then Skip (tour ends) in two of them
  if [ "$s" = welcome10-ax5 ]; then ex="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else ex=""; z=std; fi
  launch -qaRoute first-run $ex; sleep 4; snap welcome10 $z-closed-portrait
  launch -qaRoute first-run $ex -qaOrientation landscape; sleep 4; snap welcome10 $z-closed-landscape
  launch -qaRoute first-run $ex; fold 90 landscape-left; sleep 4; snap welcome10 $z-book
  launch -qaRoute first-run $ex; fold 180 landscape-left; sleep 4; snap welcome10 $z-open-landscape
  launch -qaRoute first-run $ex; fold 120 portrait; sleep 4; snap welcome10 $z-tabletop
  launch -qaRoute first-run $ex; fold 180 portrait; sleep 4; snap welcome10 $z-open-portrait
  sim-use tap --label "Skip" --device "$UDID" >/dev/null 2>&1; sleep 4; snap welcome10 $z-open-portrait-after-skip ;;
welcome11-std|welcome11-ax5) # beta 8 gate: the first-run welcome card in six poses, then Skip (tour ends) in two of them
  if [ "$s" = welcome11-ax5 ]; then ex="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else ex=""; z=std; fi
  launch -qaRoute tour/welcome $ex; sleep 4; snap welcome11 $z-closed-portrait
  launch -qaRoute tour/welcome $ex -qaOrientation landscape; sleep 4; snap welcome11 $z-closed-landscape
  launch -qaRoute tour/welcome $ex; fold 90 landscape-left; sleep 4; snap welcome11 $z-book
  launch -qaRoute tour/welcome $ex; fold 180 landscape-left; sleep 4; snap welcome11 $z-open-landscape
  launch -qaRoute tour/welcome $ex; fold 120 portrait; sleep 4; snap welcome11 $z-tabletop
  launch -qaRoute tour/welcome $ex; fold 180 portrait; sleep 4; snap welcome11 $z-open-portrait
  sim-use tap --label "Skip" --device "$UDID" >/dev/null 2>&1; sleep 4; snap welcome11 $z-open-portrait-after-skip ;;
welcome12-ax5) # welcome card at AX5, fold poses first (the Closed landscape launch before them left the fold stuck in welcome11-ax5)
  ex="-UIPreferredContentSizeCategoryName $AX5"; z=ax5
  launch -qaRoute tour/welcome $ex; sleep 6; fold 90 landscape-left; sleep 6; snap welcome12 $z-book
  launch -qaRoute tour/welcome $ex; sleep 6; fold 180 landscape-left; sleep 6; snap welcome12 $z-open-landscape
  launch -qaRoute tour/welcome $ex; sleep 6; fold 120 portrait; sleep 6; snap welcome12 $z-tabletop
  launch -qaRoute tour/welcome $ex; sleep 6; fold 180 portrait; sleep 6; snap welcome12 $z-open-portrait ;;
honestmiss-std|honestmiss-ax5|honestmiss-dark) # #718 (Max): honest-miss states, 4 poses x routes; std (light), ax5 (light), dark (std) (app_ref = claude/ branch of #718)
  case "$s" in honestmiss-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; honestmiss-dark) ex="-qaAppearance dark";; *) ex="";; esac
  for r in no-notes-update/minecraft/page no-notes-update/minecraft pc-only/dawnwalker/page pc-only/dawnwalker gamepage/dawnwalker demo; do
    t=$(echo "$r" | tr '/' '-')
    launch -qaRoute $r $ex; sleep 4; snap honestmiss $t-1-closed-portrait
    launch -qaRoute $r $ex -qaOrientation landscape; sleep 4; snap honestmiss $t-2-closed-landscape
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 4; snap honestmiss $t-3-book
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 4; snap honestmiss $t-4-tabletop
  done ;;
honestmiss2-std|honestmiss2-ax5|honestmiss2-dark) # #718 re-shoot 2: forced no-notes on dawnwalker (Minecraft is not bundled) + PC-only game page scrolled one step, each pose before and after one swipe
  case "$s" in honestmiss2-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; honestmiss2-dark) ex="-qaAppearance dark";; *) ex="";; esac
  for r in no-notes-update/dawnwalker no-notes-update/dawnwalker/page pc-only/dawnwalker/page; do
    t=$(echo "$r" | tr '/' '-')
    launch -qaRoute $r $ex; sleep 4; snap honestmiss2 $t-1-closed-portrait
    sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap honestmiss2 $t-1b-closed-portrait-swiped
    launch -qaRoute $r $ex -qaOrientation landscape; sleep 4; snap honestmiss2 $t-2-closed-landscape
    sim-use swipe --from 340,420 --to 340,150 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap honestmiss2 $t-2b-closed-landscape-swiped
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 4; snap honestmiss2 $t-3-book
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 4; snap honestmiss2 $t-4-tabletop
    sim-use swipe --from 330,620 --to 330,440 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap honestmiss2 $t-4b-tabletop-swiped
  done ;;
honestmiss3-std|honestmiss3-ax5) # #718: PC-only game page with half-screen swipes (one swipe overshoots the All updates list)
  case "$s" in honestmiss3-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; *) ex="";; esac
  r=pc-only/dawnwalker/page
  launch -qaRoute $r $ex; sleep 4
  for n in 1 2 3; do sim-use swipe --from 233,520 --to 233,330 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap honestmiss3 closed-portrait-swipe$n; done
  launch -qaRoute $r $ex -qaOrientation landscape; sleep 4
  for n in 1 2 3; do sim-use swipe --from 340,380 --to 340,250 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap honestmiss3 closed-landscape-swipe$n; done
  launch -qaRoute $r $ex; fold 90 landscape-left; sleep 4; snap honestmiss3 book
  launch -qaRoute $r $ex; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 4
  for n in 1 2; do sim-use swipe --from 330,640 --to 330,540 --duration 0.8 --device "$UDID" >/dev/null 2>&1; sleep 2; snap honestmiss3 tabletop-swipe$n; done ;;
honestmiss4-std|honestmiss4-ax5|honestmiss4-dark) # #718 58f371e1: no-notes page (no Details), missing-release page at 1 s and 11 s in six poses, PC-only band wording
  case "$s" in honestmiss4-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; honestmiss4-dark) ex="-qaAppearance dark";; *) ex="";; esac
  for r in no-notes-update/dawnwalker pc-only/dawnwalker; do
    t=$(echo "$r" | tr '/' '-')
    launch -qaRoute $r $ex; sleep 4; snap honestmiss4 $t-1-closed-portrait
    launch -qaRoute $r $ex -qaOrientation landscape; sleep 4; snap honestmiss4 $t-2-closed-landscape
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 4; snap honestmiss4 $t-3-book
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 4; snap honestmiss4 $t-4-tabletop
  done
  r=missing-update/dawnwalker
  for pose in closed-portrait closed-landscape book open-landscape tabletop open-portrait; do
    case $pose in
      closed-portrait) launch -qaRoute $r $ex ;;
      closed-landscape) launch -qaRoute $r $ex -qaOrientation landscape ;;
      book) launch -qaRoute $r $ex; fold 90 landscape-left ;;
      open-landscape) launch -qaRoute $r $ex; fold 180 landscape-left ;;
      tabletop) launch -qaRoute $r $ex; fold 90 landscape-left; sleep 2; fold 90 portrait ;;
      open-portrait) launch -qaRoute $r $ex; fold 180 portrait ;;
    esac
    sleep 1; snap honestmiss4 missing-$pose-1s
    sleep 11; snap honestmiss4 missing-$pose-11s
  done ;;
honestmiss5-std|honestmiss5-ax5|honestmiss5-dark) # #718 6675c1ae: missing-update in Book, Open landscape and Tabletop shows E-3 (not the newest update); shots right after the fold and 11 s later
  case "$s" in honestmiss5-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; honestmiss5-dark) ex="-qaAppearance dark";; *) ex="";; esac
  r=missing-update/dawnwalker
  launch -qaRoute $r $ex; fold 90 landscape-left; snap honestmiss5 book-0s; sleep 11; snap honestmiss5 book-11s
  launch -qaRoute $r $ex; fold 180 landscape-left; snap honestmiss5 open-landscape-0s; sleep 11; snap honestmiss5 open-landscape-11s
  launch -qaRoute $r $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; snap honestmiss5 tabletop-0s; sleep 11; snap honestmiss5 tabletop-11s
  launch -qaRoute $r $ex; fold 180 portrait; snap honestmiss5 open-portrait-0s; sleep 11; snap honestmiss5 open-portrait-11s ;;
honestmiss6-std|honestmiss6-ax5|honestmiss6-dark) # #718 8a91e79e: Tabletop (and Book) lower half starts with the update state; missing-update and no-notes, right after the fold and 11 s later
  case "$s" in honestmiss6-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; honestmiss6-dark) ex="-qaAppearance dark";; *) ex="";; esac
  for r in missing-update/dawnwalker no-notes-update/dawnwalker; do
    t=$(echo "$r" | tr '/' '-')
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; snap honestmiss6 $t-tabletop-0s; sleep 11; snap honestmiss6 $t-tabletop-11s
    launch -qaRoute $r $ex; fold 90 landscape-left; snap honestmiss6 $t-book-0s; sleep 11; snap honestmiss6 $t-book-11s
  done ;;
p706-std|p706-ax5) # #706 0b60ee1a (Iris): a relaunch on Minecraft 26.60 opens with its notes, and a missing update shows E-3 only, in Closed portrait, Book and Tabletop
  case "$s" in p706-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; *) ex="";; esac
  launch -qaRoute release/dawnwalker/dawnwalker@1.1; sleep 6
  for r in release/minecraft/minecraft@26.60 missing-update/dawnwalker; do
    t=$(echo "$r" | tr '/@' '--')
    launch -qaRoute $r $ex; sleep 10; state $t-closed; snap p706 $t-closed
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 10; snap p706 $t-book
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; sleep 10; snap p706 $t-tabletop
  done ;;
bookhero-std|bookhero-ax5|bookhero-dark) # #724 (Terry 1 Dec): Book shows the game's art once. Dawnwalker, a no-art game (381234) and 381248: Updates and News in Book; Swap sides; Open landscape, Tabletop, Closed unchanged
  case "$s" in bookhero-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; bookhero-dark) ex="-qaAppearance dark";; *) ex="";; esac
  for r in gamepage/dawnwalker index-game/381234 index-game/381248; do
    t=$(echo "$r" | tr '/' '-')
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 4; snap bookhero $t-book-updates
    echo "tap News: $(sim-use tap --label "News" --element-type Button --device "$UDID" 2>&1 | head -1)"; sleep 4; snap bookhero $t-book-news
  done
  launch -qaRoute gamepage/dawnwalker $ex; fold 90 landscape-left; sleep 4
  echo "tap More: $(sim-use tap --id rail.more --device "$UDID" 2>&1 | head -1)"; sleep 2; snap bookhero swap-1-menu
  echo "tap Swap sides: $(sim-use tap --label "Swap sides" --device "$UDID" 2>&1 | head -1)"; sleep 4; snap bookhero swap-2-swapped
  for r in missing-update/dawnwalker no-notes-update/dawnwalker; do t=$(echo "$r" | tr '/' '-'); launch -qaRoute $r $ex; fold 90 landscape-left; sleep 12; snap bookhero $t-book; done
  launch -qaRoute gamepage/dawnwalker $ex; fold 180 landscape-left; sleep 4; snap bookhero dawnwalker-open-landscape
  launch -qaRoute gamepage/dawnwalker $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; sleep 4; snap bookhero dawnwalker-tabletop
  launch -qaRoute gamepage/dawnwalker $ex; sleep 4; snap bookhero dawnwalker-closed ;;
p725-std|p725-ax5|p725-dark) # #725: state 3 "Couldn’t check for new PS5 updates since …" (unreachable/dawnwalker, and /never with no good read) in Closed portrait, Closed landscape, Book and Tabletop; the state sits above Play trailer in Tabletop
  case "$s" in p725-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; p725-dark) ex="-qaAppearance dark";; *) ex="";; esac
  for r in unreachable/dawnwalker unreachable/dawnwalker/never; do
    t=$(echo "$r" | tr '/' '-')
    launch -qaRoute $r $ex; sleep 8; snap p725 $t-closed-portrait
    launch -qaRoute $r $ex -qaOrientation landscape; sleep 8; snap p725 $t-closed-landscape
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 8; snap p725 $t-book
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; sleep 8; snap p725 $t-tabletop
  done ;;
p725-nonotes) # #725: Tabletop with no-notes-update/dawnwalker, std and AX5: state sits under the section tabs, above Play trailer
  for ex in "" "-UIPreferredContentSizeCategoryName $AX5"; do
    t=$(echo "${ex:-std}" | tr -cd 'a-zA-Z0-9' | cut -c1-8)
    launch -qaRoute no-notes-update/dawnwalker $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; sleep 10; snap p725 nonotes-tabletop-$t
    launch -qaRoute unreachable/dawnwalker $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; sleep 10; snap p725 unreach-tabletop-$t
  done ;;
bookswap-std|bookswap-ax5|bookswap-dark) # #724: Swap sides; fold first, then nudge the page so the More menu is rebuilt in Book, then swap: Contents must move to the right
  case "$s" in bookswap-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; bookswap-dark) ex="-qaAppearance dark";; *) ex="";; esac
  launch -qaRoute gamepage/dawnwalker $ex; fold 90 landscape-left; sleep 6; snap bookswap 0-before
  echo "tap News: $(sim-use tap --label "News" --element-type Button --device "$UDID" 2>&1 | head -1)"; sleep 3
  echo "tap What's new: $(sim-use tap --label "What’s new" --element-type Button --device "$UDID" 2>&1 | head -1)"; sleep 3
  echo "tap More: $(sim-use tap --id rail.more --device "$UDID" 2>&1 | head -1)"; sleep 2; snap bookswap 1-menu
  echo "tap Swap sides: $(sim-use tap --label "Swap sides" --device "$UDID" 2>&1 | head -1)"; sleep 4; snap bookswap 2-swapped ;;
p725-ax5b) # #725 AX5: scrolled so the state line is in the still (Closed portrait, Book, Tabletop no-notes), both variants
  for r in unreachable/dawnwalker unreachable/dawnwalker/never; do
    t=$(echo "$r" | tr '/' '-')
    launch -qaRoute $r -UIPreferredContentSizeCategoryName $AX5; sleep 6
    sim-use swipe --from 233,560 --to 233,150 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap p725b $t-closed-scrolled
    launch -qaRoute $r -UIPreferredContentSizeCategoryName $AX5; fold 90 landscape-left; sleep 6
    sim-use swipe --from 700,560 --to 700,150 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap p725b $t-book-scrolled
  done
  launch -qaRoute no-notes-update/dawnwalker -UIPreferredContentSizeCategoryName $AX5; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 10; snap p725b nonotes-tabletop-ax5
  launch -qaRoute unreachable/dawnwalker -UIPreferredContentSizeCategoryName $AX5; fold 90 landscape-left; sleep 3; fold 90 portrait; sleep 10; snap p725b unreach-tabletop-ax5 ;;
p727-std|p727-ax5) # #727: News and Upcoming error lines wrap on whole words (AX5); Closed portrait and Book
  case "$s" in p727-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; *) ex="";; esac
  for r in index-game/381248 gamepage/dawnwalker; do
    t=$(echo "$r" | tr '/' '-')
    launch -qaRoute $r $ex; sleep 5
    echo "tap News: $(sim-use tap --label "News" --element-type Button --device "$UDID" 2>&1 | head -1)"; sleep 5; snap p727 $t-closed-news
    launch -qaRoute $r $ex; fold 90 landscape-left; sleep 5
    echo "tap News: $(sim-use tap --label "News" --element-type Button --device "$UDID" 2>&1 | head -1)"; sleep 5; snap p727 $t-book-news
  done
  launch -qaRoute library/upcoming $ex; sleep 8; snap p727 upcoming-closed
  launch -qaRoute library/upcoming $ex; fold 90 landscape-left; sleep 8; snap p727 upcoming-book ;;
p731-std|p731-ax5) # #731 (placement per Iris): Copy PS5 version is an item in More after Share, in every pose, plus long-press on the status block; toast "Copied <number>"
  case "$s" in p731-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; *) ex="";; esac
  R=release/dawnwalker/dawnwalker@1.2
  more() { echo "tap More: $(sim-use tap --id rail.more --device "$UDID" 2>&1 | head -1)"; sleep 2; }
  launch -qaRoute $R $ex; sleep 6; more; snap p731 closed-portrait-more
  echo "tap Copy: $(sim-use tap --label "Copy PS5 version" --device "$UDID" 2>&1 | head -1)"; sleep 1; snap p731 closed-portrait-toast
  launch -qaRoute $R $ex -qaOrientation landscape; sleep 6; more; snap p731 closed-landscape-more
  launch -qaRoute $R $ex; fold 90 landscape-left; sleep 6; more; snap p731 book-more
  echo "tap Copy: $(sim-use tap --label "Copy PS5 version" --device "$UDID" 2>&1 | head -1)"; sleep 1; snap p731 book-toast
  launch -qaRoute $R $ex; fold 180 landscape-left; sleep 6; more; snap p731 open-landscape-more
  launch -qaRoute $R $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; sleep 10; more; snap p731 tabletop-more
  echo "tap Copy: $(sim-use tap --label "Copy PS5 version" --device "$UDID" 2>&1 | head -1)"; sleep 1; snap p731 tabletop-toast
  launch -qaRoute $R $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; sleep 10; snap p731 tabletop-rest
  launch -qaRoute no-notes-update/dawnwalker $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; sleep 10; more; snap p731 tabletop-nonotes-more ;;
p731b-std|p731b-ax5) # #731 re-shoot: fold 0 first (the earlier run inherited a fold), long-press on the status block in Closed, toast frames after Copy
  case "$s" in p731b-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; *) ex="";; esac
  R=release/dawnwalker/dawnwalker@1.2
  lp() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#ps5Status" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && { echo "no #ps5Status"; return 1; }
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    local cx=$((${x%.*} + ${w%.*} / 2)) cy=$((${y%.*} + ${h%.*} / 2))
    echo "long-press at $cx,$cy: $(sim-use swipe --from $cx,$cy --to $cx,$cy --duration 1.4 --device "$UDID" 2>&1 | head -1)"; sleep 1; }
  more() { echo "tap More: $(sim-use tap --id rail.more --device "$UDID" 2>&1 | head -1)"; sleep 2; }
  copy() { echo "tap Copy: $(sim-use tap --label "Copy PS5 version" --device "$UDID" 2>&1 | head -1)"; }
  fold 0 portrait; launch -qaRoute $R $ex; sleep 6; lp; snap p731b closed-portrait-longpress
  copy; sleep 0.4; snap p731b closed-portrait-toast-a; sleep 1; snap p731b closed-portrait-toast-b
  fold 0 portrait; launch -qaRoute $R $ex -qaOrientation landscape; sleep 6; lp; snap p731b closed-landscape-longpress
  fold 0 portrait; launch -qaRoute $R $ex; fold 90 landscape-left; sleep 6; more; snap p731b book-more
  copy; sleep 0.4; snap p731b book-toast-a
  fold 0 portrait; launch -qaRoute $R $ex; fold 180 landscape-left; sleep 6; more; snap p731b open-landscape-more
  fold 0 portrait; launch -qaRoute $R $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; sleep 10; more; snap p731b tabletop-more
  copy; sleep 0.4; snap p731b tabletop-toast-a ;;
p731c-std|p731c-ax5) # #731 (Closed: inline copy glyph at the end of the PS5 version line, id copyPS5Version; other poses use More)
  case "$s" in p731c-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; *) ex="";; esac
  R=release/dawnwalker/dawnwalker@1.2
  fold 0 portrait; launch -qaRoute $R $ex; sleep 6; snap p731c closed-portrait
  echo "tap glyph: $(sim-use tap --id copyPS5Version --device "$UDID" 2>&1 | head -1)"; sleep 0.4; snap p731c closed-portrait-toast-a; sleep 1; snap p731c closed-portrait-toast-b
  fold 0 portrait; launch -qaRoute $R $ex -qaOrientation landscape; sleep 6; snap p731c closed-landscape
  echo "tap glyph: $(sim-use tap --id copyPS5Version --device "$UDID" 2>&1 | head -1)"; sleep 0.4; snap p731c closed-landscape-toast-a
  fold 0 portrait; launch -qaRoute $R $ex; fold 90 landscape-left; sleep 6
  echo "tap More: $(sim-use tap --id rail.more --device "$UDID" 2>&1 | head -1)"; sleep 2; snap p731c book-more
  echo "tap Copy: $(sim-use tap --label "Copy PS5 version" --device "$UDID" 2>&1 | head -1)"; sleep 0.4; snap p731c book-toast-a ;;
soa-real2) # #732 real add of IGDB 416447 (PuckOFF: Reloaded) through the Add sheet against the live relay; frames of its page every 20 s for 150 s; prints UTC times for the relay and Feed logs (needs app_ref = claude/source-on-add-app)
  tapBy() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep -E "$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && { echo "no match: $1"; return 1; }
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; }
  launch -qaRoute add/keyboard; sleep 3
  sim-use type "PuckOFF" --device "$UDID" >/dev/null 2>&1; sleep 4
  echo "tap row: $(tapBy '#addRow' && echo ok)"; sleep 2; snap soareal2 1-row-tapped
  sim-use ui --device "$UDID" 2>/dev/null | grep -i "button" | head -30
  for pat in 'Add [0-9]|Add to|"Add' 'Done' 'Save'; do if sim-use ui --device "$UDID" 2>/dev/null | grep -qE "Button.*($pat)"; then echo "tap $pat: $(tapBy "Button.*($pat)" && echo ok)"; break; fi; done
  echo "ADD TAPPED AT $(date -u +%H:%M:%S)Z"; sleep 5; snap soareal2 2-after-add
  t=$(sim-use ui --device "$UDID" 2>/dev/null | grep -o '#tile-igdb-[0-9]*' | head -1); echo "tile: $t"
  [ -n "$t" ] && { tapBy "$t"; sleep 3; }
  for k in 0 1 2 3 4 5 6 7 8; do snap soareal2 3-page-$k; echo "frame $k at $(date -u +%H:%M:%S)Z"; sleep 12; done ;;
soa-real1) # #732 real add, probe: the Add sheet, type PuckOFF, dump the tree so the result row and its add control can be found (needs app_ref = claude/source-on-add-app)
  launch -qaRoute add/keyboard; sleep 3; snap soareal 1-add-sheet
  echo "sim-use help: $(sim-use --help 2>&1 | tr '\n' ' ' | cut -c1-600)"
  echo "type: $(sim-use type "PuckOFF" --device "$UDID" 2>&1 | head -2)"; sleep 4; snap soareal 2-typed ;;
bug089-std|bug089-ax5) # #739 bug-089: a release the game does not have shows E-3 in every pose: route missing-update/minecraft, then the real playscribe://release/minecraft/no-such-release (app_ref = claude/bug-089-missing-release)
  case "$s" in bug089-ax5) ex="-UIPreferredContentSizeCategoryName $AX5"; t=ax5;; *) ex=""; t=std;; esac
  posefn() { case $1 in
      closed-portrait) ;; book) fold 90 landscape-left ;; open-landscape) fold 180 landscape-left ;;
      tabletop) fold 90 landscape-left; sleep 2; fold 90 portrait ;; open-portrait) fold 180 portrait ;; esac; }
  for pose in closed-portrait closed-landscape book open-landscape tabletop open-portrait; do
    ori=""; [ $pose = closed-landscape ] && ori="-qaOrientation landscape"
    launch -qaRoute missing-update/minecraft $ex $ori; posefn $pose; sleep 1; snap bug089 $t-route-$pose-1s; sleep 11; snap bug089 $t-route-$pose-11s
    launch -qaRoute two-update $ex $ori; posefn $pose; sleep 3
    xcrun simctl openurl "$UDID" "playscribe://release/minecraft/no-such-release" >/dev/null 2>&1; sleep 2; for k in 1 2 3; do sim-use tap --label Open --device "$UDID" >/dev/null 2>&1 && break; sleep 2; done; sim-use ui --device "$UDID" 2>/dev/null | grep -iE "open|cancel" | head -4 | sed "s/^/dialog dump $pose: /"; sleep 1; snap bug089 $t-url-$pose-2s; sleep 10; snap bug089 $t-url-$pose-12s
  done ;;
alerts736) # #736 Settings "Turn on alerts" row, alerts not yet asked: Closed portrait std + AX3, Open landscape std, light and dark (app_ref = claude/settings-alerts-affordance)
  for ap in light dark; do
    for size in large accessibility-large; do
      xcrun simctl ui "$UDID" content_size $size
      launch -qaRoute settings -qaAppearance $ap; snap a736 closed-$ap-${size%%-*}
      for i in 1 2 3 4 5; do sim-use ui --device "$UDID" 2>/dev/null | grep -qi 'turn on alerts' && break; sim-use swipe --from 233,560 --to 233,260 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1; done; snap a736 closed-$ap-${size%%-*}-row
    done
    xcrun simctl ui "$UDID" content_size large
    launch -qaRoute settings -qaAppearance $ap; fold 180 landscape-left; sleep 4; snap a736 open-landscape-$ap
    for i in 1 2 3 4 5; do sim-use ui --device "$UDID" 2>/dev/null | grep -qi 'turn on alerts' && break; sim-use swipe --from 700,560 --to 700,260 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1; done; snap a736 open-landscape-$ap-row
    fold 0 portrait
  done
  xcrun simctl ui "$UDID" content_size large ;;
soa3b) # #732 deck card at AX5 after the add toast has gone (needs app_ref = claude/source-on-add-app)
  ex="-UIPreferredContentSizeCategoryName $AX5"
  for st in nothing failed; do launch -qaRoute source-on-add/dawnwalker/$st/library $ex; sleep 6; snap soa3b $st-library-top-clean; done
  launch -qaRoute source-on-add/dawnwalker/failed/library -qaOrientation landscape $ex; sleep 6; snap soa3b failed-library-landscape-clean ;;
soa3-std|soa3-ax5) # #732 Library: the tile caption while searching (scrolled), the deck card on the no-release hero, and the no-notes/dawnwalker control (needs app_ref = claude/source-on-add-app at 4858ed93 or later)
  case "$s" in soa3-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; *) ex="";; esac
  for st in searching searching15 nothing failed; do
    launch -qaRoute source-on-add/dawnwalker/$st/library $ex; sleep 2; snap soa3 $st-library-top
    sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap soa3 $st-library-scrolled
  done
  launch -qaRoute no-notes/dawnwalker $ex; sleep 3; snap soa3 control-nonotes-top
  sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap soa3 control-nonotes-scrolled
  launch -qaRoute no-notes/dawnwalker $ex -qaOrientation landscape; sleep 3; snap soa3 control-nonotes-landscape ;;
soa2) # #732 reshoot: failed in Book (std, the first run fell onto the outer display), the 0 s searching state, AX5 Closed portrait and landscape scrolled to the state line
  R=source-on-add/dawnwalker
  launch -qaRoute $R/failed; fold 90 landscape-left; sleep 5; snap soa2 failed-book-std
  xcrun simctl terminate "$UDID" $B >/dev/null 2>&1; fold 0 portrait; xcrun simctl launch "$UDID" $B -qaRoute $R/searching >/dev/null; snap soa2 searching-early-a; sleep 1; snap soa2 searching-early-b
  for st in searching searching15 nothing failed; do
    launch -qaRoute $R/$st -UIPreferredContentSizeCategoryName $AX5; sleep 2
    sim-use swipe --from 233,560 --to 233,300 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap soa2 ax5-$st-closed-portrait
    launch -qaRoute $R/$st -UIPreferredContentSizeCategoryName $AX5 -qaOrientation landscape; sleep 2
    sim-use swipe --from 340,420 --to 340,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap soa2 ax5-$st-closed-landscape
  done ;;
soa-std|soa-ax5|soa-dark|soa-rm) # #732 source on add (Max): five states on the game page in Closed portrait, Closed landscape, Book, Tabletop; Library tile and deck card (needs app_ref = claude/source-on-add-app)
  case "$s" in soa-ax5) ex="-UIPreferredContentSizeCategoryName $AX5";; soa-dark) ex="-qaAppearance dark";; *) ex="";; esac
  states="searching searching15 nothing failed found"
  if [ "$s" = soa-rm ]; then
    states="searching"; xcrun simctl spawn "$UDID" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true; xcrun simctl spawn "$UDID" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true >/dev/null 2>&1
    echo "reduce motion: $(xcrun simctl spawn "$UDID" defaults read com.apple.Accessibility ReduceMotionEnabled 2>&1)"
  fi
  for st in $states; do
    R=source-on-add/dawnwalker/$st
    launch -qaRoute $R $ex; sleep 3; snap soa $st-closed-portrait
    [ "$s" = soa-rm ] && continue
    launch -qaRoute $R $ex -qaOrientation landscape; sleep 3; snap soa $st-closed-landscape
    launch -qaRoute $R $ex; fold 90 landscape-left; sleep 5; snap soa $st-book
    launch -qaRoute $R $ex; fold 90 landscape-left; sleep 2; fold 90 portrait; sleep 5; snap soa $st-tabletop
    case "$st" in searching|nothing|failed|found) launch -qaRoute $R/library $ex; sleep 3; snap soa $st-library;; esac
  done ;;
p731e) # #731 control (Max): the existing "Spoilers shown" toast, same capture method as the Copied toast
  fold 0 portrait; launch -qaRoute spoiler-demo; sleep 6; snap p731e before
  echo "tap spoiler: $(sim-use tap --label "Story spoilers hidden, Show" --device "$UDID" 2>&1 | head -1)"; sleep 0.4; snap p731e toast-a; sleep 1; snap p731e toast-b
  R=release/dawnwalker/dawnwalker@1.2
  fold 0 portrait; launch -qaRoute $R; sleep 6
  echo "tap glyph: $(sim-use tap --id copyPS5Version --device "$UDID" 2>&1 | head -1)"; sleep 0.4; snap p731e copied-a; sleep 1; snap p731e copied-b ;;
p731d-ax5) # #731 AX5: scroll the Closed update page to the PS5 version line so the copy glyph is in the still; then tap it and snap the toast four times
  ex="-UIPreferredContentSizeCategoryName $AX5"; R=release/dawnwalker/dawnwalker@1.2
  for o in "" "-qaOrientation landscape"; do
    t=$(echo "${o:-portrait}" | tr -cd 'a-z'); fold 0 portrait; launch -qaRoute $R $ex $o; sleep 6
    sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap p731d $t-scrolled
    echo "tap glyph: $(sim-use tap --id copyPS5Version --device "$UDID" 2>&1 | head -1)"
    for k in 1 2 3 4; do snap p731d $t-toast-$k; done
  done ;;
ps4row) # #678 (Max): year on every update row; "PS4 update, plays on PS5" said once on the row and the page (needs app_ref = claude/copy-year-ps4)
  for pose in "" "-qaOrientation landscape" "-UIPreferredContentSizeCategoryName $AX5"; do
    t=$(echo "${pose:-std}" | tr -cd 'a-zA-Z0-9' | cut -c1-12)
    launch -qaRoute gamepage/dawnwalker $pose; sleep 4
    sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap ps4row list-$t
    launch -qaRoute ps4-update/dawnwalker $pose; sleep 5; snap ps4row page-$t
    launch -qaRoute ps4-update/dawnwalker $pose; sleep 4
    sim-use swipe --from 233,560 --to 233,200 --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap ps4row page-scrolled-$t
  done
  launch -qaRoute gamepage/dawnwalker; fold 180 landscape-left; sleep 4; snap ps4row list-open-landscape
  launch -qaRoute ps4-update/dawnwalker; fold 180 landscape-left; sleep 4; snap ps4row page-open-landscape
  launch -qaRoute gamepage/dawnwalker -UIPreferredContentSizeCategoryName $AX5; fold 180 landscape-left; sleep 4; snap ps4row list-open-ax5
  launch -qaRoute ps4-update/dawnwalker -UIPreferredContentSizeCategoryName $AX5; fold 180 landscape-left; sleep 4; snap ps4row page-open-ax5 ;;
ps4row2) # #678: Back from the PS4 update lands on the game's update list at the top, so the PS4 row itself is in the still (needs app_ref = claude/copy-year-ps4)
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && { echo "no #$1"; return 1; }
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; }
  for pose in "" "-qaOrientation landscape" "-UIPreferredContentSizeCategoryName $AX5"; do
    t=$(echo "${pose:-std}" | tr -cd 'a-zA-Z0-9' | cut -c1-12)
    launch -qaRoute ps4-update/dawnwalker $pose; sleep 4; tapId BackButton; snap ps4row2 list-top-$t
  done
  launch -qaRoute ps4-update/dawnwalker -qaAppearance dark; sleep 4; tapId BackButton; snap ps4row2 list-top-dark ;;
ps4row3) # #678 AX5: the PS4 row and the next rows scrolled into view, Closed portrait and landscape (needs app_ref = claude/copy-year-ps4)
  for pose in "-UIPreferredContentSizeCategoryName $AX5" "-qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5"; do
    if echo "$pose" | grep -q landscape; then t=land; sw="340,420 340,150"; else t=port; sw="233,560 233,200"; fi
    launch -qaRoute gamepage/dawnwalker $pose; sleep 4
    for n in 1 2 3; do sim-use swipe --from ${sw% *} --to ${sw#* } --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap ps4row3 ax5-$t-swipe$n; done
  done ;;
ps4row4) # #678 AX5: Back from the PS4 update, then scroll so the Patch 9.8 row (PS4 update, plays on PS5) and its date are in view (needs app_ref = claude/copy-year-ps4)
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && { echo "no #$1"; return 1; }
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; }
  for pose in "-UIPreferredContentSizeCategoryName $AX5" "-qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5"; do
    if echo "$pose" | grep -q landscape; then t=land; sw="340,420 340,200"; else t=port; sw="233,560 233,300"; fi
    launch -qaRoute ps4-update/dawnwalker $pose; sleep 4; tapId BackButton
    for n in 1 2; do sim-use swipe --from ${sw% *} --to ${sw#* } --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap ps4row4 ax5-$t-swipe$n; done
  done ;;
ps4row5) # #678 gate: the PS4 row on the update list and the release page, Closed portrait and Book, standard size
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && { echo "no #$1"; return 1; }
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; }
  launch -qaRoute ps4-update/dawnwalker; sleep 4; snap ps4row5 1-closed-page; tapId BackButton; snap ps4row5 2-closed-list
  launch -qaRoute ps4-update/dawnwalker; fold 90 landscape-left; sleep 4; snap ps4row5 3-book-page
  launch -qaRoute gamepage/dawnwalker; fold 90 landscape-left; sleep 4; snap ps4row5 4-book-gamepage ;;
blankax5) # Theo's finding: Minecraft release page blank at AX5 in Closed. Fresh launches (no Book step first), then Theo's Book-then-URL order
  for pose in "-UIPreferredContentSizeCategoryName $AX5" "-qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5"; do
    if echo "$pose" | grep -q landscape; then t=land; sw="340,420 340,200"; else t=port; sw="233,560 233,300"; fi
    launch -qaRoute release/minecraft/minecraft@26.60 $pose; sleep 8; snap blankax5 mc-$t-8s
    sim-use swipe --from ${sw% *} --to ${sw#* } --duration 0.6 --device "$UDID" >/dev/null 2>&1; sleep 2; snap blankax5 mc-$t-scrolled
    launch -qaRoute ps4-update/dawnwalker $pose; sleep 8; snap blankax5 dw-$t-8s
  done
  launch -qaRoute gamepage/minecraft -UIPreferredContentSizeCategoryName $AX5; fold 90 landscape-left; sleep 3; fold 0 portrait; sleep 2
  xcrun simctl openurl "$UDID" "playscribe://release/minecraft/minecraft@26.60" >/dev/null 2>&1; sleep 8; snap blankax5 url-after-book-8s ;;
blankax5b) # blank release page in Closed landscape: standard size, other Minecraft releases, AX3
  launch -qaRoute release/minecraft/minecraft@26.60 -qaOrientation landscape; sleep 8; snap blankax5b mc2660-land-std
  launch -qaRoute release/minecraft/minecraft@26.50 -qaOrientation landscape -UIPreferredContentSizeCategoryName $AX5; sleep 8; snap blankax5b mc2650-land-ax5
  launch -qaRoute release/minecraft/minecraft@26.60 -qaOrientation landscape -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL; sleep 8; snap blankax5b mc2660-land-ax3
  launch -qaRoute release/minecraft/minecraft@26.60 -qaOrientation landscape -UIPreferredContentSizeCategoryName UICTContentSizeCategoryXXXL; sleep 8; snap blankax5b mc2660-land-xxxl ;;
tourgate-std|tourgate-ax5) # beta 7 gate: the real intro tour, Settings > Replay tour, then Next through all three steps, every pose
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 1
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; return 0; }
  gate() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    for i in 1 2 3 4 5 6; do tapId replayTour && break; sim-use swipe --from 233,500 --to 233,200 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1; done
    sleep 4; snap tourgate "$name-1"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate "$name-2"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate "$name-3"; }
  if [ "$s" = tourgate-ax5 ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else TOURARGS=""; z=std; fi
  gate "$z-closed-portrait"
  TOURARGS="$TOURARGS -qaOrientation landscape" gate "$z-closed-landscape"
  gate "$z-book" 90 landscape-left
  gate "$z-open-landscape" 180 landscape-left
  gate "$z-tabletop" 120 portrait
  gate "$z-open-portrait" 180 portrait ;;
addlib) # #702 (bug-084): the Add to library button on a browsed game, light and dark, portrait, and Book
  launch -qaRoute index-game/381234; sleep 6; snap addlib 1-portrait-light
  launch -qaRoute index-game/381234 -qaAppearance dark; sleep 6; snap addlib 2-portrait-dark
  launch -qaRoute index-game/381234 -UIPreferredContentSizeCategoryName $AX5; sleep 6; snap addlib 3-portrait-ax5
  launch -qaRoute index-game/381234; fold 90 landscape-left; sleep 5; snap addlib 4-book-light ;;
tourgate4-std|tourgate4-ax5) # beta 7 gate: the real intro tour, Settings > Replay tour, then Next through all three steps, every pose
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 1
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; return 0; }
  gate() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    for i in 1 2 3 4 5 6; do tapId replayTour && break; sim-use swipe --from 233,500 --to 233,200 --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1; done
    sleep 4; snap tourgate4 "$name-1"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate4 "$name-2"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate4 "$name-3"; }
  if [ "$s" = tourgate4-ax5 ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else TOURARGS=""; z=std; fi
  TOURARGS="$TOURARGS -qaOrientation landscape" gate "$z-closed-landscape"
  TOURARGS="${TOURARGS% -qaOrientation landscape}"
  gate "$z-closed-portrait"
  gate "$z-book" 90 landscape-left
  gate "$z-open-portrait" 180 portrait ;;
addlib) # #702 (bug-084): the Add to library button on a browsed game, light and dark, portrait, and Book
  launch -qaRoute index-game/381234; sleep 6; snap addlib 1-portrait-light
  launch -qaRoute index-game/381234 -qaAppearance dark; sleep 6; snap addlib 2-portrait-dark
  launch -qaRoute index-game/381234 -UIPreferredContentSizeCategoryName $AX5; sleep 6; snap addlib 3-portrait-ax5
  launch -qaRoute index-game/381234; fold 90 landscape-left; sleep 5; snap addlib 4-book-light ;;
tourgate2-std|tourgate2-ax5) # tourgate redo, all six poses: the Settings panel is not at the cover display's x, so scroll inside it
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 1
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; return 0; }
  gate2() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    for i in 1 2 3 4 5 6 7 8; do
      tapId replayTour && break
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      pf=$(echo "$ui" | grep -E '"Settings"|Pause all' | head -2 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()' | tail -1)
      hf=$(echo "$ui" | grep 'Heading  "Settings"' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()')
      H=$(echo "$ui" | head -1 | sed -E 's/.* [0-9]+x([0-9]+) .*/\1/'); cx=$(( $(echo "${pf%%,*}") + $(echo "${pf#* }" | cut -dx -f1) / 2 ))
      hy=${hf#*,}; hy=${hy%% *}
      sim-use swipe --from "$cx,$((H - 40))" --to "$cx,$((${hy%.*} + 150))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    sleep 4; snap tourgate2 "$name-1"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate2 "$name-2"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate2 "$name-3"; }
  if [ "$s" = tourgate2-ax5 ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else TOURARGS=""; z=std; fi
  gate2 "$z-closed-portrait"
  TOURARGS="$TOURARGS -qaOrientation landscape" gate2 "$z-closed-landscape"
  gate2 "$z-book" 90 landscape-left
  gate2 "$z-open-landscape" 180 landscape-left
  gate2 "$z-tabletop" 120 portrait
  gate2 "$z-open-portrait" 180 portrait ;;
tourgate6-std|tourgate6-ax5) # tourgate redo, all six poses: the Settings panel is not at the cover display's x, so scroll inside it
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 1
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; return 0; }
  gate2() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    for i in $(seq 1 24); do
      tapId replayTour && break
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      pf=$(echo "$ui" | grep -E '"Settings"|Pause all' | head -2 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()' | tail -1)
      hf=$(echo "$ui" | grep 'Heading  "Settings"' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()')
      H=$(echo "$ui" | head -1 | sed -E 's/.* [0-9]+x([0-9]+) .*/\1/'); W=$(echo "$ui" | head -1 | sed -E 's/.* ([0-9]+)x[0-9]+ .*/\1/')
      if [ -n "$pf" ]; then px=${pf%%,*}; pw=${pf#* }; pw=${pw%%x*}; cx=$(( ${px%.*} + ${pw%.*} / 2 )); else cx=$((${W:-400} / 2)); fi
      hy=${hf#*,}; hy=${hy%% *}; [ -z "$hy" ] && hy=60
      sim-use swipe --from "$cx,$((H - 40))" --to "$cx,$((${hy%.*} + 150))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    sleep 4; snap tourgate6 "$name-1"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate6 "$name-2"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate6 "$name-3"; }
  if [ "$s" = tourgate6-ax5 ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else TOURARGS=""; z=std; fi
  gate2 "$z-closed-portrait"
  TOURARGS="$TOURARGS -qaOrientation landscape" gate2 "$z-closed-landscape"
  gate2 "$z-book" 90 landscape-left
  gate2 "$z-open-landscape" 180 landscape-left
  gate2 "$z-tabletop" 120 portrait
  gate2 "$z-open-portrait" 180 portrait ;;
statusscroll-std|statusscroll-ax5) # bug-087: Closed portrait Library, no tour: scroll past the hero, shoot the status cluster at top, mid and bottom
  if [ "$s" = statusscroll-ax5 ]; then SA="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else SA=""; z=std; fi
  launch -qaRoute many-updates -qaOrientation portrait $SA
  snap statusscroll "$z-0top"
  sim-use swipe --from "233,560" --to "233,160" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap statusscroll "$z-1mid"
  sim-use swipe --from "233,560" --to "233,160" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap statusscroll "$z-2lower"
  sim-use swipe --from "233,560" --to "233,160" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap statusscroll "$z-3bottom" ;;
tourgate7-std|tourgate7-ax5) # tourgate redo, all six poses: the Settings panel is not at the cover display's x, so scroll inside it
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 1
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; return 0; }
  drag7() { local f x y w h cx; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep 'Tour, step' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 0
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}; cx=$(( ${x%.*} + ${w%.*} / 2 ))
    sim-use swipe --from "$cx,$((${y%.*} + ${h%.*} + 150))" --to "$cx,$((${y%.*} + ${h%.*} + 10))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap tourgate7 "$1"; }
  gate2() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    for i in $(seq 1 24); do
      tapId replayTour && sim-use ui --device "$UDID" 2>/dev/null | grep -q "Tour, step" && break
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      pf=$(echo "$ui" | grep -E '"Settings"|Pause all' | head -2 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()' | tail -1)
      hf=$(echo "$ui" | grep 'Heading  "Settings"' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()')
      H=$(echo "$ui" | head -1 | sed -E 's/.* [0-9]+x([0-9]+) .*/\1/'); W=$(echo "$ui" | head -1 | sed -E 's/.* ([0-9]+)x[0-9]+ .*/\1/')
      if [ -n "$pf" ]; then px=${pf%%,*}; pw=${pf#* }; pw=${pw%%x*}; cx=$(( ${px%.*} + ${pw%.*} / 2 )); else cx=$((${W:-400} / 2)); fi
      hy=${hf#*,}; hy=${hy%% *}; [ -z "$hy" ] && hy=60
      sim-use swipe --from "$cx,$((H - 40))" --to "$cx,$((${hy%.*} + 150))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    sleep 4; snap tourgate7 "$name-1"
    drag7 "$name-1drag"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate7 "$name-2"
    drag7 "$name-2drag"; }
  if [ "$s" = tourgate7-ax5 ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else TOURARGS=""; z=std; fi
  gate2 "$z-closed-portrait"
  TOURARGS="$TOURARGS -qaOrientation landscape" gate2 "$z-closed-landscape"
  gate2 "$z-book" 90 landscape-left
  gate2 "$z-open-landscape" 180 landscape-left
  gate2 "$z-tabletop" 120 portrait
  gate2 "$z-open-portrait" 180 portrait ;;
tourgate8-std|tourgate8-ax5) # tourgate redo, all six poses: the Settings panel is not at the cover display's x, so scroll inside it
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 1
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; return 0; }
  drag7() { local f x y w h cx; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep 'Tour, step' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 0
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}; cx=$(( ${x%.*} + ${w%.*} / 2 ))
    sim-use swipe --from "$cx,$((${y%.*} + ${h%.*} + 150))" --to "$cx,$((${y%.*} + ${h%.*} + 10))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap tourgate8 "$1"; }
  gate2() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    for i in $(seq 1 24); do
      tapId replayTour && sim-use ui --device "$UDID" 2>/dev/null | grep -q "Tour, step" && break
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      pf=$(echo "$ui" | grep -E '"Settings"|Pause all' | head -2 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()' | tail -1)
      hf=$(echo "$ui" | grep 'Heading  "Settings"' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()')
      H=$(echo "$ui" | head -1 | sed -E 's/.* [0-9]+x([0-9]+) .*/\1/'); W=$(echo "$ui" | head -1 | sed -E 's/.* ([0-9]+)x[0-9]+ .*/\1/')
      if [ -n "$pf" ]; then px=${pf%%,*}; pw=${pf#* }; pw=${pw%%x*}; cx=$(( ${px%.*} + ${pw%.*} / 2 )); else cx=$((${W:-400} / 2)); fi
      hy=${hf#*,}; hy=${hy%% *}; [ -z "$hy" ] && hy=60
      sim-use swipe --from "$cx,$((H - 40))" --to "$cx,$((${hy%.*} + 150))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    sleep 4; snap tourgate8 "$name-1"
    drag7 "$name-1drag"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate8 "$name-2"
    drag7 "$name-2drag"; }
  if [ "$s" = tourgate8-ax5 ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else TOURARGS=""; z=std; fi
  gate2 "$z-tabletop" 120 portrait ;;
tourgate10-std|tourgate10-ax5|tourgate10-ax5skip) # tourgate redo, all six poses: the Settings panel is not at the cover display's x, so scroll inside it
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 1
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; return 0; }
  drag7() { local f x y w h cx; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep 'Tour, step' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 0
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}; cx=$(( ${x%.*} + ${w%.*} / 2 ))
    sim-use swipe --from "$cx,$((${y%.*} + ${h%.*} + 150))" --to "$cx,$((${y%.*} + ${h%.*} + 10))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 2; snap tourgate10 "$1"; }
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
      sleep 2; snap tourgate10 "$name-0-welcome"
      sim-use tap --label "Take the tour" --device "$UDID" >/dev/null 2>&1; sleep 4
    fi
    sleep 3; snap tourgate10 "$name-1"
    drag7 "$name-1drag"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate10 "$name-2"
    drag7 "$name-2drag"
    sim-use tap --label "Done" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate10 "$name-3-done"; }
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
    if sim-use ui --device "$UDID" 2>/dev/null | grep -q "tourWelcome"; then sim-use tap --label "Skip" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate10 "$name-skip-welcome"
    else sim-use tap --label "Skip tour" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate10 "$name-skip-tour"; fi; }
  if [ "$s" != tourgate10-std ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else TOURARGS=""; z=std; fi
  if [ "$s" != tourgate10-ax5skip ]; then
  gate2 "$z-closed-portrait"
  TOURARGS="$TOURARGS -qaOrientation landscape" gate2 "$z-closed-landscape"
  gate2 "$z-book" 90 landscape-left
  gate2 "$z-open-landscape" 180 landscape-left
  gate2 "$z-tabletop" 120 portrait
  gate2 "$z-open-portrait" 180 portrait
  skipgate "$z-closed-portrait"
  fi
  skipgate "$z-tabletop" 120 portrait
  if [ "$s" = tourgate10-ax5skip ]; then
    launch -qaRoute gamepage/drova-forsaken-kin-141490; sleep 9; snap tourgate10 drova-std
  fi ;;
tourgate3-std) # tourgate redo, all six poses: the Settings panel is not at the cover display's x, so scroll inside it
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 1
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; return 0; }
  gate2() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    for i in 1 2 3 4 5 6 7 8; do
      tapId replayTour && break
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      pf=$(echo "$ui" | grep -E '"Settings"|Pause all' | head -2 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()' | tail -1)
      hf=$(echo "$ui" | grep 'Heading  "Settings"' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()')
      H=$(echo "$ui" | head -1 | sed -E 's/.* [0-9]+x([0-9]+) .*/\1/'); cx=$(( $(echo "${pf%%,*}") + $(echo "${pf#* }" | cut -dx -f1) / 2 ))
      hy=${hf#*,}; hy=${hy%% *}
      sim-use swipe --from "$cx,$((H - 40))" --to "$cx,$((${hy%.*} + 150))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    sleep 4; snap tourgate3 "$name-1"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate3 "$name-2"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate3 "$name-3"; }
  if [ "$s" = tourgate3-ax5 ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; z=ax5; else TOURARGS=""; z=std; fi
  TOURARGS="$TOURARGS -qaOrientation landscape" gate2 "$z-closed-landscape"
  gate2 "$z-closed-portrait"
  gate2 "$z-book" 90 landscape-left
  gate2 "$z-open-portrait" 180 portrait ;;
tourgate5) # tourgate redo, all six poses: the Settings panel is not at the cover display's x, so scroll inside it
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && return 1
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; return 0; }
  gate2() { local name=$1; shift
    launch -qaRoute settings $TOURARGS
    [ $# -gt 0 ] && { fold "$@"; sleep 3; }
    for i in 1 2 3 4 5 6 7 8; do
      tapId replayTour && break
      ui=$(sim-use ui --device "$UDID" 2>/dev/null)
      pf=$(echo "$ui" | grep -E '"Settings"|Pause all' | head -2 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()' | tail -1)
      hf=$(echo "$ui" | grep 'Heading  "Settings"' | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()')
      H=$(echo "$ui" | head -1 | sed -E 's/.* [0-9]+x([0-9]+) .*/\1/'); cx=$(( $(echo "${pf%%,*}") + $(echo "${pf#* }" | cut -dx -f1) / 2 ))
      hy=${hf#*,}; hy=${hy%% *}
      sim-use swipe --from "$cx,$((H - 40))" --to "$cx,$((${hy%.*} + 150))" --duration 0.5 --device "$UDID" >/dev/null 2>&1; sleep 1
    done
    sleep 4; snap tourgate5 "$name-1"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate5 "$name-2"
    sim-use tap --label "Next" --device "$UDID" >/dev/null 2>&1; sleep 4; snap tourgate5 "$name-3"; }
  for z in ax5 std; do
    if [ $z = ax5 ]; then TOURARGS="-UIPreferredContentSizeCategoryName $AX5"; else TOURARGS=""; fi
    gate2 "$z-tabletop" 120 portrait
  done ;;
updatestab) # beta 7 gate (bug-075 other door): open an update from the Updates tab, then Open portrait, Book, Open portrait, Closed
  tapId() { local f x y w h; f=$(sim-use ui --device "$UDID" 2>/dev/null | grep "#$1" | head -1 | grep -o '([0-9.,-]* [0-9.x]*)' | tr -d '()'); [ -z "$f" ] && { echo "no #$1"; return 1; }
    x=${f%%,*}; y=${f#*,}; y=${y%% *}; w=${f#* }; w=${w%x*}; h=${f##*x}
    sim-use tap -x $((${x%.*} + ${w%.*} / 2)) -y $((${y%.*} + ${h%.*} / 2)) --device "$UDID" >/dev/null 2>&1; sleep 3; }
  launch -qaRoute two-update/updates; sleep 10; snap updatestab 1-list
  tapId feedRow; snap updatestab 3-opened
  fold 180 portrait; sleep 3; snap updatestab 4-open-portrait
  fold 90 landscape-left; sleep 3; snap updatestab 5-book
  fold 180 portrait; sleep 3; snap updatestab 6-open-portrait-again
  fold 0 portrait; sleep 3; snap updatestab 7-closed-again ;;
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
video) # row 9: hinge sweep recording with frame timing
  launch -qaRoute library/playing; fold 180 landscape-left
  sim-use record-video --device "$UDID" --fps 60 --output "$OUT/$SHA-video-sweep.mp4" >/dev/null 2>&1 & rp=$!
  sleep 3; for a in 180 170 160 150 140 130 120 110 100 90 80 70 60 70 80 90 100 110 120 130 140 150 160 170 180; do sim-use ios fold $a --device "$UDID" >/dev/null 2>&1; sleep 1.5; done
  sleep 2; kill -INT $rp 2>/dev/null; wait $rp 2>/dev/null
  if command -v ffprobe >/dev/null; then ffprobe -v error -select_streams v -show_entries frame=pts_time -of csv=p=0 "$OUT/$SHA-video-sweep.mp4" \
    | python3 -c 'import sys;t=[float(x) for x in sys.stdin if x.strip()];g=[(b-a)*1000 for a,b in zip(t,t[1:])];print("frames",len(t),"(frames are emitted only when the screen changes: gaps are NOT hitches; row 9 needs the app frame log) max gap ms",round(max(g),1) if g else 0,"gaps>100ms",sum(x>100 for x in g))' | tee "$OUT/$SHA-video-frame-gaps.txt"; fi ;;
esac; done
[ -z "${FAILED:-}" ] || { echo "FAILED:$FAILED"; exit 1; }
