---
name: blind-fix-limit
description: Use when a CI run, Duo scenario, Mac run or test has failed once and you are about to push a second fix for the same failure. After one failed attempt, the next push must carry a diagnostic (a log line, frame dump or probe) that names the cause, not another guess.
---

# Blind fix limit

One guess is allowed. After that, measure.

## The rule
1. A check fails. You may push **one** fix based on what the failure already shows.
2. If the same failure comes back, the next push **must add a diagnostic** that will show the cause on the next run. Examples:
   - a `Logger` line at `.notice` level (info lines are not kept by the simulator's log store), read back in the run with `xcrun simctl spawn "$UDID" log show --last 8m --info --predicate 'subsystem == "co.codeconnectors.playscribe"'`
   - the outline or frame dump of the failing screen (`sim-use ui`, the `#foldAudit` and `#poseProbe` lines)
   - a probe test or route that prints the value you are guessing about
3. Read the diagnostic, name the cause in one line, then fix. Say the cause in the commit message.
4. If the cause is the harness rather than the app, fix or work around the harness, and say so. Never change app behaviour to suit a simulator.
5. After three runs with no named cause, stop and tell the thread what you know, what you don't know, and the cheapest next probe.

## Why
- 12 Nov assessment, pattern 2: four Mac runs went into one reachability test. Each run's own diagnosis was something one diagnostic run would have shown at once.
- #839 (6 Dec): Book stills kept landing in Safari. Two runs tuned a settle time blind. The third run added `browser` log lines, which showed the simulator holding Tabletop for 27 s mid-fold. The app was right, and the fix went into the harness.

- bug-257 (28 Dec): after a fold into Tabletop the layout stayed squeezed. Three guesses (#1140, #1141 and one more) cost about four hours. One line that printed the window's safe area, its keyboard layout guide, the presented screens and the window list named the cause in one run: a stale keyboard guide with no keyboard. For any layout fault after a fold, a sheet or the keyboard, print those four first.

## Not this
- Re-running a job once to rule out a runner hiccup is fine, but a re-run is not a fix and doesn't count as the guess.
- Never skip, loosen or quarantine a test to stop the loop.
