#!/bin/bash
# Boots the test simulator and turns off iOS background services that starve the tests. Usage: quiet_simulator.sh <udid>
#
# Without it (run 52813118453), about eight minutes into the tests iOS started PosterBoard and its wallpaper extensions together, and the
# machine crawled for about two minutes: a 5 s timer took 85 s and the app got 3.7 s of CPU. With it (run 52819408185) no timer gap was
# over 21 s, no test stalled, and the tests took 343 s, against 444 to 636 s in five runs of the same day. That is one run, so the link
# to the harness renders that took over 120 s (runs 52779662623 and 52779667517) is likely, not proven.
# The tests read nothing from these services. No test or limit changes here. The step takes about 4.5 minutes, most of it the boot that
# the test step used to wait for.
#
# It never fails the job: a service it can't turn off is named in the log and the tests run as before.
UDID="$1"
NAMES='PosterBoard|healthappd|fitnessintelligenced|fitnesscoachingd|amsengagementd|mediaanalysisd|photoanalysisd|SafariBookmarksSyncAgent'

xcrun simctl boot "$UDID" 2>/dev/null
xcrun simctl bootstatus "$UDID" -b | tail -1

in_sim() { xcrun simctl spawn "$UDID" "$@"; }
labels="$(in_sim launchctl list 2>/dev/null | awk '{ print $3 }' | grep -iE "$NAMES" | grep -v '^UIKitApplication:' | sort -u)"
[ -n "$labels" ] || { echo "quiet simulator: none of the services is listed; launchctl list has $(in_sim launchctl list 2>/dev/null | wc -l) lines"; exit 0; }
for label in $labels; do
  how=""
  for domain in system user/foreground "user/$(id -u)"; do
    in_sim launchctl disable "$domain/$label" 2>/dev/null
    in_sim launchctl bootout "$domain/$label" 2>/dev/null && { how="$domain"; break; }
  done
  echo "quiet simulator: $label $([ -n "$how" ] && echo "off in $how" || echo "NOT turned off")"
done
echo "quiet simulator: still running: $(in_sim launchctl list 2>/dev/null | awk '$1 != "-" { print $3 }' | grep -iE "$NAMES" | tr '\n' ' ')"
exit 0
