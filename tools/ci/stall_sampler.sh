#!/bin/bash
# Names the cause of a stalled unit test (gamePageOverlapProbe, runs 51786195290 and 52779662623: one render of 2 to 15 s took
# over 120 s, a different case each time, and the log could not say whether the app was busy, waiting or starved of CPU).
#
#   stall_sampler.sh watch <build.log> <out dir>     run in the background beside xcodebuild; stop it with kill
#   stall_sampler.sh report <out dir>                print what was caught, short enough for the job log
#
# When the log has been quiet for QUIET seconds while the app runs, it saves the machine's load, the app's CPU time and a 2 s
# stack sample. CPU time that climbs with the clock means the app was busy; CPU time that stands still on an idle machine means it
# was waiting; a high load with little CPU time means the runner was starved. It only reads: it never fails or stops a test.
APP="${APP:-Playscribe}" QUIET="${QUIET:-15}" EVERY="${EVERY:-5}" PER_STALL="${PER_STALL:-3}" MOST="${MOST:-24}"

size() { wc -c < "$1" 2>/dev/null | tr -d ' ' || true; }

watch() {
  local log="$1" out="$2" last="" quiet=0 here=0 n=0 now pid f
  mkdir -p "$out"
  while [ "$n" -lt "$MOST" ]; do
    sleep "$EVERY"
    now="$(size "$log")"
    if [ "$now" != "$last" ]; then last="$now"; quiet=0; here=0; continue; fi
    quiet=$((quiet + EVERY))
    [ "$quiet" -ge "$QUIET" ] && [ "$here" -lt "$PER_STALL" ] || continue
    pid="$(pgrep -x "$APP" | head -1)"
    [ -n "$pid" ] || continue
    n=$((n + 1)); here=$((here + 1))
    f="$out/stall-$(printf %02d "$n")"
    {
      echo "at $(date -u +%H:%M:%S) UTC, log quiet for ${quiet} s"
      echo "load: $(uptime | sed 's/.*load/load/')"
      echo "app cpu: $(ps -o %cpu=,time= -p "$pid")"
      echo "last test: $(grep -aE 'Test (case )?.*started' "$log" | tail -1 | cut -c1-200)"
      echo "busiest:"; ps -Aro %cpu=,time=,comm= | head -8 | sed 's/^/  /'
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
  [ "$any" = 1 ] || echo "no stall caught (log never quiet for ${QUIET} s with the app running)"
  return 0
}

case "$1" in
  watch) watch "$2" "$3" ;;
  report) report "$2" ;;
  *) echo "usage: $0 watch <log> <out> | report <out>" >&2; exit 2 ;;
esac
