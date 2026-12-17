#!/bin/bash
# Scan lab CI driver (test-only). Called by .github/workflows/scan-lab-ci.yml, one subcommand per step:
#   xcodegen-fallback  (approval-gated) install XcodeGen from Homebrew core only if every guard passes first
#   preflight  check the runner and tools, pick the device type and runtime, snapshot existing simulators
#   scratch    make the three red-control worktrees of this commit under this run's own temp folder
#   build      build five configurations; every exit is recorded in logs/build-<name>.exit, failures continue
#   cases      run ten cases, each in its own process on its own new simulator; every exit is recorded in
#              logs/<case>.exit (a number, or "infra:<why>"); expected test failures continue
#   judge      strict verdict: exit expectation per case, then the exact-outcome checker on every log
#   cleanup    delete only this run's simulators and scratch worktrees (always runs, also after a cancel)
#
# The steps run under `bash --noprofile --norc -eo pipefail` (the workflow sets `shell: bash`). Nothing here
# relies on -e to stop at an expected failure: each command whose exit matters is captured with `|| rc=$?`.
# Written for macOS /bin/bash 3.2 (the runner image's bash): no arrays under -u, mapfile, ${x,,} or wait -n, and
# no `case` inside $( ) (3.2 mis-parses it; test_scan_lab_ci.py rejects it). The workflow runs /bin/bash -n first.
# Under pipefail never end a captured pipeline with `head`: if head exits early the writer can die of SIGPIPE and the
# pipeline fails (suspected, unconfirmed, in run 49757331992). Use sed -n 1p, which reads all its input.
#
# Owned resources, and nothing else is touched:
#   simulators named "$TAG<case>" (TAG = scanlab-<run id>-<attempt>-), never one in the preflight snapshot
#   worktrees and files under $STATE (= $RUNNER_TEMP/scanlab-<run id>-<attempt>)
#   ./logs and ./dd in this job's checkout

set -eo pipefail

: "${GITHUB_RUN_ID:?}" "${GITHUB_RUN_ATTEMPT:?}" "${RUNNER_TEMP:?}"
TAG="scanlab-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT-"
STATE="$RUNNER_TEMP/scanlab-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
SCRATCH="$STATE/scratch"
LOGS="${SCAN_LAB_LOGS:-logs}"
XCODE_VERSION="${XCODE_VERSION:-27.1}"
XCODEGEN_VERSION="${XCODEGEN_VERSION:-2.48.0}"
LAB_FLAGS='OTHER_SWIFT_FLAGS=$(inherited) -DSCAN_LAB'
RETRY_SLEEP="${SCAN_LAB_RETRY_SLEEP:-5}"
O=-only-testing:PlayscribeTests/OuterCoverScopeTests
B="$O -only-testing:PlayscribeTests/ScanLabLaunchTests"
mkdir -p "$LOGS" "$STATE"

say() { echo "$*"; }
err() { echo "::error::$*"; }
warn() { echo "::warning::$*"; }

# name build selection [env...]; the project comes from the build (normal and lab use the checkout).
case_table() {
  cat <<EOF
normal normal O
normal-optin normal O TEST_RUNNER_PLAYSCRIBE_SCAN_LAB_OPT_IN=1
lab-off lab B TEST_RUNNER_SCAN_LAB_RUN=lab TEST_RUNNER_SCAN_LAB_EXPECT=off
lab-on lab B TEST_RUNNER_SCAN_LAB_RUN=lab TEST_RUNNER_SCAN_LAB_EXPECT=on TEST_RUNNER_PLAYSCRIBE_SCAN_LAB_OPT_IN=1
red-leak-global lab B
red-leak-app leak-app O
red-leak-test leak-test B
red-declared-lab-normal-build normal O TEST_RUNNER_SCAN_LAB_RUN=lab TEST_RUNNER_SCAN_LAB_EXPECT=off
red-recompute-on recompute B TEST_RUNNER_SCAN_LAB_RUN=lab TEST_RUNNER_SCAN_LAB_EXPECT=on TEST_RUNNER_PLAYSCRIBE_SCAN_LAB_OPT_IN=1
red-recompute-off recompute B TEST_RUNNER_SCAN_LAB_RUN=lab TEST_RUNNER_SCAN_LAB_EXPECT=off
EOF
}
CASES=$(case_table | cut -d' ' -f1 | tr '\n' ' ')
BUILDS="normal lab leak-app leak-test recompute"

project_for() {
  case "$1" in
    normal|lab) echo ios/Playscribe.xcodeproj ;;
    *) echo "$SCRATCH/$1/ios/Playscribe.xcodeproj" ;;
  esac
}

# Run a command in the background with output to a file and wait for it, so a cancel signal reaches our
# trap at once instead of after xcodebuild finishes. Returns the command's own exit status.
CHILD=""
run_logged() {
  out=$1; shift
  "$@" > "$out" 2>&1 &
  CHILD=$!
  rc=0; wait "$CHILD" || rc=$?
  CHILD=""
  return "$rc"
}

# Shut down (a failure here, e.g. "current state: Shutdown", is expected and ignored) then delete, retried.
release_sim() {
  u=$1
  xcrun simctl shutdown "$u" >> "$LOGS/simctl.log" 2>&1 || say "shutdown $u: not running or refused; deleting anyway" >> "$LOGS/simctl.log"
  n=0
  while [ "$n" -lt 3 ]; do
    if xcrun simctl delete "$u" >> "$LOGS/simctl.log" 2>&1; then echo "$u" >> "$STATE/sims.deleted"; return 0; fi
    n=$((n + 1)); sleep "$RETRY_SLEEP"
  done
  warn "could not delete simulator $u after 3 tries"
  return 1
}

# UDIDs of this run's simulators that still exist. Ours = named with this run's TAG and either in the ledger of
# simulators this run created, or (only when preflight's snapshot exists) absent from that snapshot. A TAG-named
# simulator that is in the snapshot, or that we cannot prove we made, is never touched.
own_sims() {
  xcrun simctl list -j devices | python3 -c '
import json, sys
tag = sys.argv[1]
def words(p):
    try: return set(open(p).read().split())
    except OSError: return None
created, before = words(sys.argv[2]) or set(), words(sys.argv[3])
for devs in json.load(sys.stdin)["devices"].values():
    for d in devs:
        u = d["udid"]
        if not d["name"].startswith(tag): continue
        if u in created or (before is not None and u not in before): print(u)
        else: print("leaving " + d["name"] + " " + u + ": not provably created by this run", file=sys.stderr)
' "$TAG" "$STATE/sims.created" "$STATE/sims.before"
}

# ------------------------------------------------------------------------------------- xcodegen-fallback
# Homebrew core `xcodegen` BOTTLE only, used only when XcodeGen is absent. In order, failing closed at each:
#  1. GitHub-hosted runner only. On GitHub (GITHUB_ACTIONS=true) brew is always the image's /opt/homebrew/bin/brew;
#     a SCAN_LAB_BREW override there is refused, not ignored. The override exists only for the offline mock tests.
#  2. brew's formula data: homebrew/core xcodegen, stable == XCODEGEN_VERSION, revision 0, no runtime dependencies,
#     not installed, not deprecated, a bottle for XCODEGEN_BOTTLE_TAG (and == XCODEGEN_BOTTLE_SHA256 when pinned).
#  3. `brew fetch --force-bottle` downloads the bottle only (no build, no install). The cached file must be named for
#     this version and tag, and its locally computed sha256 must equal the formula's (and the pin).
#  4. `brew install --force-bottle` pours it. Afterwards brew must record version == XCODEGEN_VERSION and
#     poured_from_bottle, and the xcodegen on PATH must be brew's and report XCODEGEN_VERSION; else the job fails
#     before XcodeGen is used.
# Auto-update, API refresh, upgrades, dependents checks, cleanup and analytics are off for every brew call.
BREW_IMAGE=/opt/homebrew/bin/brew
XCODEGEN_BOTTLE_TAG="${XCODEGEN_BOTTLE_TAG:-arm64_golden_gate}"   # the tag ios.yml's 15 Dec log poured on this image
FORMULA=homebrew/core/xcodegen

formula_check() {   # mode (pre|post); reads brew's formula JSON on stdin; prints "OK <sha256>" or the problems
  python3 -c '
import json, sys
mode, want, tag, pin = sys.argv[1:5]
try: f = json.load(sys.stdin)["formulae"]
except Exception as e: print("unreadable formula data: %s" % e); sys.exit(0)
if len(f) != 1: print("expected one formula, got %d" % len(f)); sys.exit(0)
f = f[0]; p = []
if f.get("full_name") != "xcodegen" or f.get("tap") != "homebrew/core": p.append("not homebrew/core xcodegen: %s %s" % (f.get("full_name"), f.get("tap")))
v = (f.get("versions") or {}).get("stable")
if v != want: p.append("formula stable version is %s, not %s" % (v, want))
if f.get("revision", 0) != 0: p.append("formula revision %s" % f.get("revision"))
if not (f.get("versions") or {}).get("bottle"): p.append("no bottle")
if f.get("dependencies"): p.append("runtime dependencies %s" % f["dependencies"])
if f.get("disabled") or f.get("deprecated"): p.append("disabled or deprecated")
b = ((((f.get("bottle") or {}).get("stable") or {}).get("files")) or {}).get(tag)
if not b: p.append("no bottle for %s" % tag)
elif pin and b.get("sha256") != pin: p.append("bottle sha256 %s, pinned %s" % (b.get("sha256"), pin))
inst = f.get("installed") or []
if mode == "pre" and inst: p.append("already installed by brew: %s" % [i.get("version") for i in inst])
if mode == "post":
    if len(inst) != 1 or inst[0].get("version") != want: p.append("brew records installed %s" % [i.get("version") for i in inst])
    elif inst[0].get("poured_from_bottle") is not True: p.append("not poured from a bottle (built from source?)")
print("OK %s" % b.get("sha256") if not p else "; ".join(p))
' "$1" "$XCODEGEN_VERSION" "$XCODEGEN_BOTTLE_TAG" "${XCODEGEN_BOTTLE_SHA256:-}"
}

xcodegen_fallback() {
  [ "${RUNNER_ENVIRONMENT:-}" = github-hosted ] || { err "runner is '${RUNNER_ENVIRONMENT:-unset}', not github-hosted: refusing to install anything"; return 1; }
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    [ -z "${SCAN_LAB_BREW:-}" ] || { err "SCAN_LAB_BREW is set on GitHub Actions: refusing (only $BREW_IMAGE is allowed here)"; return 1; }
    BREW=$BREW_IMAGE
  else
    BREW="${SCAN_LAB_BREW:-$BREW_IMAGE}"
  fi
  if command -v xcodegen > /dev/null; then say "xcodegen already on PATH: nothing to install (preflight checks its version)"; return 0; fi
  [ -x "$BREW" ] || { err "no Homebrew at $BREW: refusing (this fallback uses only the image's Homebrew)"; return 1; }
  export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1 \
    HOMEBREW_NO_INSTALL_UPGRADE=1 HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1 HOMEBREW_API_AUTO_UPDATE_SECS=31536000
  info=""; info=$("$BREW" info --json=v2 --formula "$FORMULA" 2> "$LOGS/brew-info.err") || { err "brew info failed: $(head -c 300 "$LOGS/brew-info.err")"; return 1; }
  printf '%s' "$info" > "$LOGS/brew-info-xcodegen.json"
  verdict=""; verdict=$(printf '%s' "$info" | formula_check pre)
  case "$verdict" in OK*) ;; *) err "refusing to fetch or install: $verdict"; return 1 ;; esac
  sha=${verdict#OK }
  say "formula check passed: xcodegen $XCODEGEN_VERSION, bottle $XCODEGEN_BOTTLE_TAG sha256 $sha"
  rc=0; run_logged "$LOGS/brew-fetch.log" "$BREW" fetch --force-bottle --formula "$FORMULA" || rc=$?
  cat "$LOGS/brew-fetch.log"
  [ "$rc" = 0 ] || { err "brew fetch of the bottle failed (exit $rc): nothing installed"; return 1; }
  file=""; file=$("$BREW" --cache --force-bottle --formula "$FORMULA") || { err "brew --cache failed: nothing installed"; return 1; }
  case "$(basename "$file")" in
    xcodegen--"$XCODEGEN_VERSION.$XCODEGEN_BOTTLE_TAG".bottle.tar.gz|*--xcodegen--"$XCODEGEN_VERSION.$XCODEGEN_BOTTLE_TAG".bottle.tar.gz) ;;
    *) err "brew would use '$(basename "$file")', not the $XCODEGEN_VERSION $XCODEGEN_BOTTLE_TAG bottle: nothing installed"; return 1 ;;
  esac
  [ -f "$file" ] || { err "fetched bottle $file is missing: nothing installed"; return 1; }
  got=""; got=$(shasum -a 256 "$file" | cut -d' ' -f1) || { err "could not hash $file: nothing installed"; return 1; }
  [ "$got" = "$sha" ] || { err "bottle sha256 $got differs from the formula's $sha: nothing installed"; return 1; }
  say "bottle verified before install: $(basename "$file") sha256 $got"
  rc=0; run_logged "$LOGS/brew-install.log" "$BREW" install --force-bottle --formula "$FORMULA" || rc=$?
  cat "$LOGS/brew-install.log"
  [ "$rc" = 0 ] || { err "brew install failed (exit $rc)"; return 1; }
  post=""; post=$("$BREW" info --json=v2 --formula "$FORMULA" 2>> "$LOGS/brew-info.err" | formula_check post) || post="brew info after install failed"
  case "$post" in OK*) ;; *) err "after install: $post"; return 1 ;; esac
  where=$(command -v xcodegen) || where=""
  [ "$where" = "$(dirname "$BREW")/xcodegen" ] || { err "xcodegen on PATH is '${where:-none}', not brew's $(dirname "$BREW")/xcodegen"; return 1; }
  xv=""; xv=$(xcodegen --version 2>&1 | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | sed -n 1p) || xv=""
  [ "$xv" = "$XCODEGEN_VERSION" ] || { err "installed xcodegen reports '${xv:-nothing}', expected $XCODEGEN_VERSION"; return 1; }
  say "installed and verified: xcodegen $XCODEGEN_VERSION poured from bottle $XCODEGEN_BOTTLE_TAG at $where"
}

# ---------------------------------------------------------------------------------------------- preflight
preflight() {
  bad=0
  [ "${RUNNER_ENVIRONMENT:-}" = github-hosted ] || { err "runner is '${RUNNER_ENVIRONMENT:-unset}', not github-hosted: this job assumes a VM discarded after the job"; bad=1; }
  if [ -z "${DEVELOPER_DIR:-}" ] || [ ! -d "$DEVELOPER_DIR" ]; then err "DEVELOPER_DIR '${DEVELOPER_DIR:-}' is not on this runner"; bad=1; fi
  for t in git python3 xcrun xcodebuild; do command -v "$t" > /dev/null || { err "$t not found"; bad=1; }; done
  if command -v xcodegen > /dev/null; then
    v=$(xcodegen --version 2>&1 | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | sed -n 1p) || v=""
    [ "$v" = "$XCODEGEN_VERSION" ] || { err "xcodegen is '${v:-unknown}', expected $XCODEGEN_VERSION"; bad=1; }
  else
    err "xcodegen $XCODEGEN_VERSION is not installed on this runner, and this workflow installs nothing (see the plan's approval-gated fallback)"; bad=1
  fi
  [ "$bad" = 0 ] || return 1
  # Capture all output, then take line 1. The old `xcodebuild -version | head -1` failed preflight in run 49757331992
  # with a correct "Xcode 27.1" in hand; the log has no component exit status, so the cause is unconfirmed. A likely
  # mechanism under pipefail: head exits after one line and xcodebuild's next write dies of SIGPIPE. This form
  # avoids that, and on a real nonzero exit it reports the status and everything xcodebuild printed.
  xout=""; xrc=0; xout=$(xcodebuild -version 2>&1) || xrc=$?
  if [ "$xrc" != 0 ]; then
    err "xcodebuild -version exited $xrc; its complete output follows"
    printf '%s\n' "$xout" | sed 's/^/  xcodebuild: /'
    return 1
  fi
  xv=$(printf '%s\n' "$xout" | sed -n 1p)
  [ "$xv" = "Xcode $XCODE_VERSION" ] || { err "DEVELOPER_DIR gives '$xv', expected Xcode $XCODE_VERSION"; return 1; }
  say "$xv; xcodegen $XCODEGEN_VERSION; $(git --version); $(python3 --version)"
  json=""; json=$(xcrun simctl list -j devicetypes runtimes) || { err "simctl list failed"; return 1; }
  printf '%s' "$json" | python3 -c '
import json, sys
d = json.load(sys.stdin)
t = [x["identifier"] for x in d["devicetypes"] if x["name"] == "iPhone Duo"]
r = [x["identifier"] for x in d["runtimes"] if x.get("isAvailable") and x["identifier"].endswith("iOS-27-1")]
if not t or not r: sys.exit("no iPhone Duo device type or available iOS 27.1 runtime")
print("DEVTYPE=" + t[0]); print("RUNTIME=" + r[0])
' > "$STATE/dev.env" || { err "no iPhone Duo device type or available iOS 27.1 runtime on this runner"; return 1; }
  # Every simulator that existed before this run: cleanup never deletes one of these, whatever its name.
  xcrun simctl list -j devices | python3 -c '
import json, sys
for devs in json.load(sys.stdin)["devices"].values():
    for d in devs: print(d["udid"])
' > "$STATE/sims.before" || { err "could not snapshot existing simulators"; return 1; }
  say "existing simulators before this run: $(wc -l < "$STATE/sims.before" | tr -d ' ')"
}

# ------------------------------------------------------------------------------------------------ scratch
scratch() {
  mkdir -p "$SCRATCH"
  for x in leak-app leak-test recompute; do
    echo "$SCRATCH/$x" >> "$STATE/worktrees.created"   # ledger first, so cleanup sees a half-made one
    git worktree add --detach "$SCRATCH/$x" HEAD
  done
  # RED1a: SCAN_LAB in the app target only (both configurations). RED1b: in the unit-test target only.
  python3 - "$SCRATCH/leak-app/ios/project.yml" "$SCRATCH/leak-test/ios/project.yml" <<'PY'
import sys
app, test = sys.argv[1], sys.argv[2]
s = open(app).read()
for old in ("SWIFT_ACTIVE_COMPILATION_CONDITIONS: DEBUG INTERNAL\n", "SWIFT_ACTIVE_COMPILATION_CONDITIONS: INTERNAL\n"):
    assert s.count(old) == 1, "app configuration line changed; refusing to guess: " + old
    s = s.replace(old, old[:-1] + " SCAN_LAB\n")
open(app, "w").write(s)
s = open(test).read()
old = ("  PlayscribeTests:\n    type: bundle.unit-test\n    platform: iOS\n    sources:\n      - path: PlayscribeTests\n"
       "    dependencies:\n      - target: Playscribe\n    settings:\n      base:\n        GENERATE_INFOPLIST_FILE: YES\n")
assert s.count(old) == 1, "PlayscribeTests block changed; refusing to guess"
open(test, "w").write(s.replace(old, old + '        SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) SCAN_LAB"\n'))
PY
  # RED3: atLaunch recomputed on every read (the reviewed red-control diff).
  (cd "$SCRATCH/recompute" && git apply ios/tools/qa/scan-lab-red-recompute-control.diff)
  for x in leak-app leak-test recompute; do
    (cd "$SCRATCH/$x/ios" && xcodegen generate) > "$LOGS/xcodegen-$x.log" 2>&1
    git -C "$SCRATCH/$x" diff --stat
  done
}

# -------------------------------------------------------------------------------------------------- build
build() {
  failed=0
  for name in $BUILDS; do
    proj=$(project_for "$name"); exitf="$LOGS/build-$name.exit"
    echo "infra:not-finished" > "$exitf"
    if [ ! -d "$proj" ]; then echo "infra:no-project" > "$exitf"; err "build $name: no project at $proj"; failed=1; continue; fi
    rc=0
    case "$name" in
      lab|recompute) run_logged "$LOGS/build-$name.log" xcodebuild build-for-testing -project "$proj" -scheme Playscribe \
          -destination 'generic/platform=iOS Simulator' -derivedDataPath "dd/$name" CODE_SIGNING_ALLOWED=NO "$LAB_FLAGS" || rc=$? ;;
      *) run_logged "$LOGS/build-$name.log" xcodebuild build-for-testing -project "$proj" -scheme Playscribe \
          -destination 'generic/platform=iOS Simulator' -derivedDataPath "dd/$name" CODE_SIGNING_ALLOWED=NO || rc=$? ;;
    esac
    echo "$rc" > "$exitf"
    grep -E 'error:|\*\* (BUILD|TEST)' "$LOGS/build-$name.log" | sort -u | head -20 || true
    say "build $name exit $rc"
    [ "$rc" = 0 ] || { err "build $name failed (exit $rc); its cases will be infrastructure failures"; failed=1; }
  done
  return "$failed"
}

# -------------------------------------------------------------------------------------------------- cases
CUR_CASE=""; CUR_SIM=""
on_signal() {
  trap - INT TERM
  warn "cancelled during ${CUR_CASE:-no case}"
  if [ -n "$CHILD" ]; then kill "$CHILD" 2> /dev/null || true; fi
  if [ -n "$CUR_CASE" ]; then echo "infra:cancelled" > "$LOGS/$CUR_CASE.exit"; fi
  if [ -n "$CUR_SIM" ]; then release_sim "$CUR_SIM" || true; fi
  exit 130
}

run_case() {
  name=$1; build=$2; selkey=$3; shift 3
  exitf="$LOGS/$name.exit"; CUR_CASE=$name
  echo "infra:not-finished" > "$exitf"
  bx=$(cat "$LOGS/build-$build.exit" 2> /dev/null) || bx=missing
  if [ "$bx" != 0 ]; then echo "infra:build-$build-$bx" > "$exitf"; err "case $name: build $build is $bx"; CUR_CASE=""; return 1; fi
  if [ "$selkey" = B ]; then sel=$B; else sel=$O; fi
  sim=""
  if ! sim=$(xcrun simctl create "$TAG$name" "$DEVTYPE" "$RUNTIME" 2>> "$LOGS/simctl.log"); then
    echo "infra:simctl-create" > "$exitf"; err "case $name: could not create a simulator"; CUR_CASE=""; return 1
  fi
  CUR_SIM=$sim; echo "$sim $TAG$name" >> "$STATE/sims.created"
  say "case $name on new simulator $sim"
  rc=0
  # $sel is unquoted on purpose: one or two -only-testing: words, no spaces or globs inside them.
  run_logged "$LOGS/$name.log" env "$@" xcodebuild test-without-building -project "$(project_for "$build")" \
    -scheme Playscribe -destination "id=$sim" -derivedDataPath "dd/$build" $sel CODE_SIGNING_ALLOWED=NO || rc=$?
  echo "$rc" > "$exitf"
  say "case $name xcodebuild exit $rc"
  sr=0; release_sim "$sim" || sr=1
  CUR_SIM=""; CUR_CASE=""
  return "$sr"
}

cases() {
  [ -f "$STATE/dev.env" ] || { err "no device type: preflight did not finish"; return 1; }
  . "$STATE/dev.env"
  trap on_signal INT TERM
  infra=0
  # Read the table on fd 3 so nothing in a case (xcodebuild, simctl) can swallow the remaining lines.
  while read -r line <&3; do
    set -- $line
    run_case "$@" || infra=1
  done 3<<EOF
$(case_table)
EOF
  trap - INT TERM
  return "$infra"
}

# -------------------------------------------------------------------------------------------------- judge
judge() {
  bad=0; : > "$LOGS/verdicts.txt"
  python3 ios/tools/qa/test_scan_lab_check.py > "$LOGS/checker-selftest.txt" 2>&1 || { err "checker self-test failed"; bad=1; }
  for name in $CASES; do
    rc=$(cat "$LOGS/$name.exit" 2> /dev/null) || rc=missing
    case "$name" in red-*) want=nonzero ;; *) want=0 ;; esac
    case "$rc" in
      ''|missing) v="$name: NO EXIT RECORDED (infrastructure)"; bad=1 ;;
      infra:*) v="$name: INFRASTRUCTURE ${rc#infra:}"; bad=1 ;;
      *[!0-9]*) v="$name: unreadable exit '$rc'"; bad=1 ;;
      *)
        if [ "$want" = 0 ] && [ "$rc" != 0 ]; then v="$name: xcodebuild exit $rc, expected 0"; bad=1
        elif [ "$want" = nonzero ] && [ "$rc" = 0 ]; then v="$name: xcodebuild exit 0, expected the intended test failure"; bad=1
        else v="$name: exit $rc as expected"; fi ;;
    esac
    echo "$v" >> "$LOGS/verdicts.txt"
    case "$rc" in ''|missing|infra:*) continue ;; esac
    cr=0; python3 ios/tools/qa/scan_lab_check.py "$name" "$LOGS/$name.log" > "$LOGS/verdict-$name.txt" 2>&1 || cr=$?
    cat "$LOGS/verdict-$name.txt" >> "$LOGS/verdicts.txt"
    [ "$cr" = 0 ] || bad=1
  done
  if [ "$bad" = 0 ]; then echo "ALL TEN CASES MATCHED" >> "$LOGS/verdicts.txt"; else echo "NOT MATCHED" >> "$LOGS/verdicts.txt"; fi
  cat "$LOGS/verdicts.txt"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then cat "$LOGS/verdicts.txt" >> "$GITHUB_STEP_SUMMARY" || true; fi
  return "$bad"
}

# ------------------------------------------------------------------------------------------------ cleanup
# A helper, so no `case` sits inside a $( ): macOS /bin/bash 3.2 reads a pattern's `)` there as the end of the $(.
in_scratch() {
  case "$1" in "$SCRATCH"/*) return 0 ;; esac
  return 1
}

cleanup() {
  fail=0
  if command -v xcrun > /dev/null && xcrun simctl help > /dev/null 2>&1; then
    left=""; left=$(own_sims) || { warn "could not list simulators"; fail=1; }
    for u in $left; do release_sim "$u" || fail=1; done
    still=""; still=$(own_sims) || fail=1
    if [ -n "$still" ]; then err "simulators of this run still present: $still"; fail=1; fi
  elif [ -s "$STATE/sims.created" ]; then
    err "simctl is unavailable but this run created simulators"; fail=1
  fi
  say "simulators created $(cat "$STATE/sims.created" 2> /dev/null | wc -l | tr -d ' '), deleted $(cat "$STATE/sims.deleted" 2> /dev/null | wc -l | tr -d ' ')"
  # Worktrees: only paths under this run's own scratch folder, from git's own list and from our ledger.
  wts=""
  wts=$(git worktree list --porcelain 2> /dev/null | sed -n 's/^worktree //p' | while read -r p; do
    if in_scratch "$p"; then echo "$p"; fi; done) || true
  for p in $wts $(cat "$STATE/worktrees.created" 2> /dev/null); do
    case "$p" in "$SCRATCH"/*) ;; *) warn "refusing to remove $p: outside $SCRATCH"; fail=1; continue ;; esac
    git worktree remove --force --force "$p" > /dev/null 2>&1 || true
    if [ -e "$p" ]; then rm -rf "$p" || { warn "could not remove $p"; fail=1; }; fi
  done
  git worktree prune || fail=1
  if git worktree list --porcelain 2> /dev/null | grep -q "^worktree $SCRATCH/"; then err "scratch worktrees still registered"; fail=1; fi
  rm -rf "$SCRATCH" || fail=1
  say "cleanup $( [ "$fail" = 0 ] && echo complete || echo INCOMPLETE )"
  return "$fail"
}

case "${1:-}" in
  preflight|scratch|build|cases|judge|cleanup) "$1" ;;
  xcodegen-fallback) xcodegen_fallback ;;
  *) echo "usage: $0 xcodegen-fallback|preflight|scratch|build|cases|judge|cleanup" >&2; exit 2 ;;
esac
