#!/bin/bash
# Names the cause of a stalled unit test (gamePageOverlapProbe, runs 51786195290 and 52779662623: one render of 2 to 15 s took
# over 120 s, a different case each time, and the log could not say whether the app was busy, waiting or starved of CPU).
#
#   stall_sampler.sh watch <build.log> <out dir>     run in the background beside xcodebuild; stop it with kill
#   stall_sampler.sh report <out dir>                print what was caught, short enough for the job log
#
# When the log or the app has been quiet for QUIET seconds, it saves the machine's load, the app's CPU time and a 2 s stack sample. CPU time that climbs with the clock means the app was busy; CPU time that stands still on an idle machine means it
# was waiting; a high load with little CPU time means the runner was starved. It only reads: it never fails or stops a test.
APP="${APP:-Playscribe}" QUIET="${QUIET:-15}" EVERY="${EVERY:-5}" PER_STALL="${PER_STALL:-3}" MOST="${MOST:-24}"

size() { wc -c < "$1" 2>/dev/null | tr -d ' ' || true; }

# "12:34.56" or "1:02:03.45" (ps time) as whole hundredths of a second.
cpu_hundredths() { awk -F: '{ t = 0; for (i = 1; i <= NF; i++) t = t * 60 + $i; printf "%d", t * 100 }'; }
busiest() { ps -Aro %cpu=,comm= | head -"$1" | awk '{ c = $1; $1 = ""; n = split($0, a, "/"); printf "%s %s; ", c, a[n] }'; }

# Two triggers, because the log is written in chunks and can look busy (or quiet) when the app isn't: the log quiet for QUIET seconds, or
# the app past its launch using under a tenth of one core for QUIET seconds. Every look also adds a line to timeline.txt, so a slow
# render's time in the log can be matched with what the machine was doing, stack or no stack.
watch() {
  local log="$1" out="$2" last="" quiet=0 here=0 n=0 now pid f cpu cpu_last=0 pid_last="" idle=0 idle_here=0 why
  mkdir -p "$out"
  while :; do
    sleep "$EVERY"
    pid="$(pgrep -x "$APP" | head -1)"
    [ -n "$pid" ] || continue
    [ "$pid" = "$pid_last" ] || { pid_last="$pid"; cpu_last=0; idle=0; idle_here=0; }
    cpu="$(ps -o time= -p "$pid" | tr -d ' ' | cpu_hundredths)"; cpu="${cpu:-0}"
    echo "$(date -u +%H:%M:%S) load $(sysctl -n vm.loadavg 2>/dev/null | tr -d '{}') app +$((cpu - cpu_last)) of ${cpu} (1/100 s); $(busiest 5)" >> "$out/timeline.txt"
    if [ "$cpu" -gt 1000 ] && [ $((cpu - cpu_last)) -lt $((EVERY * 10)) ]; then idle=$((idle + EVERY)); else idle=0; idle_here=0; fi
    cpu_last="$cpu"
    now="$(size "$log")"
    if [ "$now" != "$last" ]; then last="$now"; quiet=0; here=0; else quiet=$((quiet + EVERY)); fi
    why=""
    if [ "$idle" -ge "$QUIET" ] && [ "$idle_here" -lt "$PER_STALL" ]; then why="app idle for ${idle} s"; idle_here=$((idle_here + 1))
    elif [ "$quiet" -ge "$QUIET" ] && [ "$here" -lt "$PER_STALL" ]; then why="log quiet for ${quiet} s"; here=$((here + 1)); fi
    [ -n "$why" ] && [ "$n" -lt "$MOST" ] || continue
    n=$((n + 1))
    f="$out/stall-$(printf %02d "$n")"
    {
      echo "at $(date -u +%H:%M:%S) UTC, $why"
      echo "load: $(uptime | sed 's/.*load/load/')"
      echo "app cpu: $(ps -o %cpu=,time= -p "$pid")"
      echo "last test: $(grep -aE 'Test (case )?.*started' "$log" | tail -1 | cut -c1-200)"
      echo "busiest: $(busiest 8)"
    } > "$f.txt" 2>&1
    sample "$pid" 2 -file "$f.sample" > /dev/null 2>&1 || echo "sample failed" >> "$f.txt"
    echo "app cpu 2 s later: $(ps -o %cpu=,time= -p "$pid")" >> "$f.txt"
  done
}

# The main thread's heaviest path in a `sample` file, deepest frames last: where it spent most of the 2 s.
main_path() {
  awk '
    /^ *[0-9]+ Thread_.*main-thread/ { on = 1; total = $1; next }
    on && /^ *[0-9]+ Thread_/ { exit }
    on && NF == 0 { exit }
    on { line = $0; gsub(/^[ +!:|]*/, "", line); split(line, a, " "); if (a[1] + 0 >= total * 0.5) print line }
  ' "$1" | tail -"${2:-25}" | cut -c1-170
}

report() {
  local f any=0
  for f in "$1"/stall-*.txt; do
    [ -f "$f" ] || continue
    any=1
    echo "--- ${f##*/}"; cat "$f"
    [ -f "${f%.txt}.sample" ] && { echo "main thread, heaviest path:"; main_path "${f%.txt}.sample" | sed 's/^/  /'; }
  done
  [ "$any" = 1 ] || echo "no stall caught (neither the log nor the app was quiet for ${QUIET} s)"
  if [ -f "$1/timeline.txt" ]; then echo "--- timeline, every ${EVERY} s"; cut -c1-230 "$1/timeline.txt"; fi
  return 0
}

case "$1" in
  watch) watch "$2" "$3" ;;
  report) report "$2" ;;
  *) echo "usage: $0 watch <log> <out> | report <out>" >&2; exit 2 ;;
esac
