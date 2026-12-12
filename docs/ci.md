# CI plan: faster, and scalable

Times are estimates (durations) from the retired 80-minute Mac gate and a typical hosted
`xcode-27` run. Measure the first runs after merge and correct this table.

## Where the time goes today

GitHub CI is already about 4 min. The old slow part, the Mac gate, is retired: nothing runs on or depends on Terry's Mac. Poses run in the cloud (CI and Limrun).

| Stage | Where | Now |
|---|---|---|
| Build and unit tests | GitHub, `ios.yml` on main (measured: run #224, 4 min) | ~4 min |
| Five-pose gate (`gate.sh`, 5 to 6 poses serial, ~17 min each with stills) | Retired (was Terry's Mac). Poses now run headless in CI and on Limrun | n/a |

The retired Mac gate was slow because a pose is set by pressing Device Hub through Accessibility, which is one GUI, so poses cannot overlap
on the Mac. Hosted runners are headless, so they cannot press it either.

## Plan

| # | Change | Saves | Status |
|---|---|---|---|
| 1 | `ios.yml` runs unit tests and the UI-test compile as two parallel jobs; the compile uses a generic simulator destination (no boot). Measured: the compile job takes under 1 min, so on 0.5.0 (where it is an extra step) this keeps PR CI at the unit time | 0 on main, the compile step on 0.5.0 | this PR |
| 2 | Measured and dropped: CI-only build settings (no previews, index store, dwarf) made no difference (unit 4m23 vs about 4m on main), and an early simulator boot made it worse (10 min). Not worth the risk | 0 | tried |
| 3 | `xcodegen` installed only if missing, Homebrew auto-update and cleanup off; job timeouts so a hang costs 30 min, not 6 hours | ~1 min, hang cost | this PR |
| 4 | Gate: `STILLS=0` by default (stills only on request or for release tags). Stills are re-presses of the pose, about 15 s each, plus 4 captures per pose | ~25 min of the 80 | next, on the 0.5.0 gate.sh |
| 5 | Gate tiers: PR tier = Closed + Tabletop (the two layouts that differ most), full five poses nightly and on `v*` tags | PR gate ~80 to ~25 min | next |
| 6 | Pose without Device Hub: an internal-build launch argument `-qaPose book/tabletop/open` that feeds `DuoReader` a synthetic division. Pose-sensitive suites then run headless, in parallel (one job per pose, 6 jobs), on hosted runners; the real-fold gate stays for release only | PR gate ~80 to ~15 min, no Mac | Terry said yes (7 Nov 2026). Built as `QAPose` in `Duo.swift`, `-qaPose book` or `tabletop`, internal builds only. Mac scripts opt in with `QA_HEADLESS_POSE=1`. Limits: the fold is synthetic (a few percent off the real one until calibrated), and a script that relaunches the app once and then changes pose (posepath.sh) does not carry `-qaPose` to later poses |
| 7 | Build once, test in shards: `build-for-testing` uploaded as an artifact, shards `test-without-building` | scales with suite size | after 6 |
| 8 | Test selection by changed paths (docs, backend: no iOS jobs; already true via path filters) | n/a | done |

## Not worth doing
- Caching DerivedData: the project has no SPM packages, and a fresh checkout changes every file's mtime, so Xcode rebuilds the
  Swift modules anyway. Revisit if packages are added.
- Parallel simulator clones on a Mac for poses: retired with the Mac gate.

## Runner queue (measured 7 Nov)

Per PR run, the `unit` job time was a median 9.4 min before #355 and 8.7 min after (no change), but the wait for a runner before it started went from 1.6 min to 8.1 min (22 and 9 runs). Each push costs several macOS runners on one shared pool (Precheck compile, unit, and formerly ui-build), so the UI-test compile now runs as the last step of `unit` instead of as its own job. Check after about 10 runs: queue wait should drop and job time rise ~1.5 min. To revert, restore the `ui-build` job from the git history of `.github/workflows/ios.yml`.

## Precheck (quiet compile check before a PR)

`precheck.yml` runs on pushes to `claude/**` that touch `ios/**`. It runs `build-for-testing` for the `Playscribe` and `PlayscribeUI` schemes on the Xcode 27.1 runner and always finishes green, so GitHub sends no failed-run email. The verdict is the name of the `verdict` job (`PRECHECK PASS` or `PRECHECK FAIL <file>:<line> <error>`) and the `precheck` commit status. Engineers read it, fix, push again, and open the PR only on PASS (AGENTS.md, "Precheck first"). Compile errors then never reach the PR runs in `ios.yml`; test failures still do.

## Relay check (quiet test run for relay changes)

`.github/workflows/relay-check.yml` runs `relay/test/worker.test.mjs` on `claude/*` pushes that touch `relay/**`, because the
iOS checks and Precheck only watch `ios/**`. Like Precheck it always finishes green (no failure email): read RELAY PASS or
RELAY FAIL in the `verdict` job name, or the `relay-tests` commit status. Open or merge a relay PR only on RELAY PASS.

## Sign gate (QA and design signs, enforced by GitHub)
`.github/workflows/sign-gate.yml` sets the commit status `signs` on every PR into main. It is `success` only when a comment on the PR names the PR's **current head SHA** (full or first 7+ characters) on its own line as `QA-SIGN <sha>` (Quinn, or a backup QA signer), and, if the PR changes app UI (`ios/Playscribe/`, `ios/Shared/`, `ios/PlayscribeWidget/`, `site/`, `brand/`), also `DESIGN-SIGN <sha>` (Iris, or the backup design signer). Backend-only PRs need only the QA sign, and so do test-only PRs: the test targets (`ios/PlayscribeTests/`, `ios/PlayscribeUITests/`, `backend/test/`, `relay/test/`) sit outside the design paths. A PR that also touches an app file still needs both (test-only #834 went green on QA alone; #839, tests plus app, waits for both). When the head moves, the old signs stop counting and the status goes back to pending. Signers keep writing their usual sign comment (what they opened, conditions); the one `QA-SIGN`/`DESIGN-SIGN` line is what GitHub reads. A ruleset on main requires `signs` and blocks direct pushes and force pushes to main. A PR push, reopen, ready-for-review or label change reaches the gate through `workflow_run` after `sign-gate-trigger.yml` (a do-nothing `pull_request` job with no permissions) completes, and a comment reaches it through `issue_comment`; both run main's copy of the gate. The gate's own `pull_request_target` trigger was removed (oia-0207-05): every run of it ended in `startup_failure` (an invalid-workflow rejection on that event; the API gives no text), so `signs` only appeared after a comment until #832. Limit: every agent acts as Terry's GitHub account, so GitHub proves a sign was posted for that exact SHA, not which agent typed it.

**Backup signers (Terry, 5 Dec 2026: no sign waits on one person's queue).** QA: Quinn owns it; Priya and Theo are backups. Design: Iris owns it; Ezra is the backup. Whichever signer is free takes the PR. Nobody signs a PR they wrote or paired on (Theo never backs up a Priya PR or his own, and the same goes for Priya). A backup applies the same evidence and taste bar, and starts the sign comment with their own name. Quinn and Iris spot-check backup signs and stay the owners. The gate reads only the sign line, so a backup's sign counts with no workflow change.

## Risk lanes and auto-merge
The sign gate sorts each PR into a lane by what it touches (Terry, 3 Dec 2026: lighter sign-offs for low-risk changes).

| Lane | What qualifies | Signs needed |
|---|---|---|
| L0 | Only `docs/`, `CHANGELOG.md` or `README.md` | None; `signs` goes green by itself |
| lane:copy | Label `lane:copy`, at most 5 files and 40 changed lines, all `ios/Playscribe/**/*.swift`, `.strings` or `.stringsdict` | `QA-SIGN` only; design sign waived |
| Default | Everything else | `QA-SIGN`, plus `DESIGN-SIGN` if app UI changes |

Source data JSON (`backend/src/sources/*.json`) is not in L0: it keeps a QA-SIGN, so auto-merge cannot land it before Backend CI passes. `CLAUDE.md`, `AGENTS.md` and `SKILLS.md` steer every agent, so they keep signs too. Lanes only waive signs. Precheck and every other rule still apply, and a PR that mixes lanes follows the strictest file.

GitHub's merge queue is not available on a personal repository, so it is not set up. Auto-merge is the stand-in: once the repo setting "Allow auto-merge" is on, enable it after opening a PR with `gh api -X PUT repos/tezbo/playscribe/pulls/<n>/ccr/auto_merge -f merge_method=squash`, and park the thread. Terry turned the setting on (3 Dec 2026), so after opening a PR run `tools/merge-pr.sh --auto <PR> <head sha>` and park the thread; it squash-merges when `signs` goes green. Once signs are already in, `tools/merge-pr.sh <PR> <signed sha>` merges at once, as before.

## iOS UI on main (ci-ios-ui-main-watch)
`.github/workflows/ios-ui-main-watch.yml` runs every 6 hours. When anything under `ios/` changed on main since the last iOS UI run on main, it dispatches iOS UI on main with the workflow's own token, so a red run emails nobody. Every hour, the newest finished iOS UI run on main that the issue doesn't name yet gets a comment on the open issue "iOS UI on main" (it creates the issue if none is open). A red run gets "RED at <sha>: <run link>" and the failing tests. The first green run after a red one gets "green again: <run link>". Quinn reads the issue at every sign and before each go, and the release gate checks it. It checks hourly rather than on `workflow_run`, because a run dispatched with `GITHUB_TOKEN` fires no `workflow_run` when it completes, so the first watched run (47660561507) went red without a word. This exists because iOS UI used to run on main only when someone dispatched it, so `testHeroDeckCardOpensItsUpdate` stayed red from #805 until 6 Dec 2026 without anyone seeing it.
