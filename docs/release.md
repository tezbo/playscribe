# Releasing to TestFlight

Nothing ships to TestFlight by itself. Merging to main never uploads a build; only a release tag does.

1. **Scope.** The release manager lists what is in `## x.y.z` of CHANGELOG.md, adds connected feature
   recommendations, and asks Terry whether anything else should go in. Every `## x.y.z` section ends with this
   standing line (from the first build after #1166, 30 Dec 2026): "Feedback you send through TestFlight adds an entry to
   Playscribe’s public issue tracker. The entry shows whether it was a screenshot or a crash, the build number and an ID.
   Your comment, screenshots and device details aren’t posted there. Please still leave out personal details."
   What to Test is written for any tester, in a neutral voice: it says what to do and what to see, and never names
   or speaks to a particular person or team member (no "what you found", no playtester or teammate names). Terry,
   2026-11-30, before adding more testers.
2. **Three sign-offs** on that exact commit, each naming its SHA:
   - **Backend and data** (QA thread): the feed, alerts and links for the release's games are right.
   - **Front end** (QA thread): docs/ux-acceptance.md passes in every pose, driven by taps, not stills alone: every
     row, card and control on a screen the release touches is tapped and lands where a player expects (a patch row
     opens that patch). Captures or a recording show each journey.
   - **UX and UI** (designer thread): the release keeps the core purpose, PS5 game update journals, clear and
     first, and new features fit without crowding it.
3. **On device.** The signed-off commit goes to TestFlight, so Terry can try it on real hardware before the review. Nothing is installed from a Mac or over USB; every agent runs in the cloud (Terry, 11 Dec 2026).
4. **Sprint review.** Terry gets a complete, working demo of every new feature in the release, built from the
   signed-off commit: simulator captures in each pose and a clickable walkthrough. The designer helps put it
   together. Go is asked for only at this review.
5. **Go.** Only after Terry says go: make sure the heading no longer says "(candidate, not released)" (it is dropped when the notes are final), then tag that commit
   `vX.Y.Z`. `.github/workflows/testflight.yml` builds it, sets the version from the tag and
   the next build number, and uploads it (job `beta`, macOS). Its `finish` job (Linux) then waits up to 100 minutes for
   Apple to process the build, sets the section as "What to Test" and adds the internal tester group. If Apple is slower
   than that, re-run only the failed `finish` job: it never rebuilds (beta 5's single job was cancelled at 45 minutes
   while Apple processed a good upload, run 50119263060).

   **How to tag (any agent, no Mac).** Agents' git pushes cannot create tags (the proxy returns 403), so run the
   **Release to TestFlight** workflow (`release.yml`, workflow_dispatch on `main`) with `version` (`0.5.4`), `sha`
   (the full signed-off main SHA), `approval` (the id or a quote of Terry's go message) and `dry_run`. Run it once
   with `dry_run: true`, then with `false`. It refuses unless the SHA is on main, every push-triggered run on it
   passed, an iOS run on it succeeded (if main's tip has none, run `ios.yml` on main first), the CHANGELOG section
   exists without "candidate", and the tag is new or already at that SHA. It then creates the tag and calls
   `testflight.yml` itself (a tag made by the workflow token fires no push event). It does not wait for an Approve
   click (the `testflight` environment has no required reviewer), so never ask Terry to click one; after a successful
   upload it creates the GitHub release with the CHANGELOG section as notes. `notes_only: true` creates just the
   GitHub release for a tag that already exists at that SHA (no tag, no build), e.g. to backfill v0.5.3. Terry's go is still required for
   every release; the workflow only removes the manual tag push. A person can still push a `v*` tag by hand.

**Checking a TestFlight build.** A TestFlight or App Store build carries a receipt, so the `playscribe://` QA routes
(including `playscribe://first-run`) do nothing there by design (#231). To see first run on such a build, delete the
app and install it again; use Settings, Reset to first run only on a developer build.

Versions: patch (0.2.1) for fixes only, minor (0.3.0) for features, 1.0.0 for the App Store launch.

## Sprint-end beta
Terry said "Yes to all" on 3 Dec 2026 (`cmsg_0158fPo4KUquo5U1yUvNer8v987pPye83t57DUarMifX4L`): a TestFlight beta is cut automatically at each sprint end, with no new "go". Pass that message id as `approval` for betas only. Conditions: main is green; the release gate passes on the exact SHA (top-300 coverage not below the last beta, full intro tour in all six poses at standard and AX5, Quinn and Nadia signs); the CHANGELOG What to Test section has landed; scope was frozen at sprint start. Nadia and Quinn run `release.yml` (dry run, then real) at sprint end. Sprint 1 ends 5 Dec 20:10Z. Public versions still need Terry's own "go X.Y.Z".

## Sprint-close cost record
At every sprint's close the process thread adds one record to the cost dashboard's Sprint history (Claude cost and tokens by agent and model, Limrun credits, Actions minutes, cards done, estimated against actual hours, PRs merged, bugs fixed, coverage change). Nadia links it in the sprint review. The steps are in the shared folder at `process/sprint-close-cost-record.md`.

## Bundle IDs and the Home Screen widget

`ios/project.yml` has one setting, `PLAYSCRIBE_BUNDLE_ID` (default `co.codeconnectors.playscribe`). The app uses it,
the widget is `<id>.widget` and the App Group is `group.<id>` (read at runtime from Info.plist `PlayscribeAppGroup`).
The release lane overrides it with the App Store Connect app's id (`tezbo.Playscribe`), so TestFlight builds use
`tezbo.Playscribe`, `tezbo.Playscribe.widget` and `group.tezbo.Playscribe`.

Registration. Automatic signing is the first plan: the first 0.5.0 release lane run (with `-allowProvisioningUpdates`
and the Admin API key) is expected to create the widget App ID `tezbo.Playscribe.widget` and the App Group
`group.tezbo.Playscribe` itself, and to add App Groups to `tezbo.Playscribe`. This is unverified until the lane runs.
The existing app record and identifier `tezbo.Playscribe` need no re-registration.

Fallback, only if the lane fails with "doesn't include the App Groups capability" or similar: Terry registers by hand.
1. developer.apple.com, Certificates, Identifiers & Profiles, Identifiers, App Groups, add `group.tezbo.Playscribe`.
2. Identifiers, `tezbo.Playscribe`, enable App Groups, select that group, Save.
3. Identifiers, add an App ID `tezbo.Playscribe.widget` (Explicit, no capabilities but App Groups with the same group).
4. Re-run the release lane. If it still fails with the same message, step 2 or 3 is missing.
No App Store Connect app record is needed for the widget.

## Deleting leftover branches

Agents' git pushes cannot delete remote branches (the proxy returns 403), so any agent runs **Delete leftover
branches** (`branch-delete.yml`, workflow_dispatch on `main`) with `branches` (space-separated `name@sha` pairs, up to
50), `approval` (the id or a quote of Terry's yes) and `dry_run` (run `true` first). It refuses kept branches (main,
`feed`, `gh-pages`, `ps5-index-update`, `backup/*`, `release/*`, `rc/*`), a moved tip, an open PR, and an unmerged branch unless
`allow_unmerged` is true, re-checks just before deleting, and prints a restore command per branch. `approval` quotes
Terry's yes or the coordinator's, under Terry's cloud admin grant (12 Nov 2026).

## Roadmap

The version plan and backlog live in docs/roadmap.md, owned by the product owner.

## Keeping the board current

The release manager keeps the release's card on the sprint board (https://claude.ai/artifact/T5NNq75hBh7Yu9SGt28BEU)
current at each gate. Update the card's `note` (the current SHA, which sign-offs are in, and what blocks), and add
one `activity` entry for each build, QA result and blocker, including Leo's steps since he cannot write to the board.
Use small writes and don't re-read the whole board.

## Outside-player build (t-081)

`release.yml` takes `outside_build` (default false). True builds with `PLAYSCRIBE_OUTER_COVER=NO`: no outer cover step in the tour, no Outer display, Outer cover test or Outer display check rows in Settings, no cover registration (root or scan-time) and no reading camera. Scan with camera keeps its own camera prompt. The team-only Settings sections are off too: Video lab, Haptics check, Team alerts and Crash the app; a phone that had Team alerts on tells the alert service `team=false` at its next registration. The default build, Terry's and Jun's, is unchanged. The run summary and the testflight job both print "Build kind: outside (outer cover off)" or "Build kind: internal (outer cover on)". In the app the switch is `OuterCoverBuild.enabled` (Info.plist `PlayscribeOuterCover`).
