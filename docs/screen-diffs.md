# Screen diffs on PRs

Every pull request gets one comment, kept up to date, that lists only the screens that look different from main, with
before, after and diff images. People review those few screens instead of reshooting and rereading the whole set.
Workflow: `.github/workflows/screen-diffs.yml`. Compare step: `ios/tools/qa/screen_diff.py`. Card: qa-screen-diffs-on-prs.

## How it works

1. `scope` checks whether the PR touches anything that can change a still: `ios/Playscribe`, `ios/Shared`,
   `ios/PlayscribeWidget`, `ios/project.yml` or `ios/PlayscribeTests/Harness`. If not, the comment says nothing changed and
   no macOS runner is used.
2. Two `render` jobs run side by side on the free `xcode-27` runner, one for each side. **Before** is main's latest commit (the merge ref's
   first parent) and **after** is the PR merged into main. Both use the PR's fold harness, so only the app code differs. The
   before side builds main's own tests (and UI tests) beside the PR's harness, so a PR test that calls new app code can't stop
   main building (#507). If the PR's harness itself doesn't build against main, main falls back to its own harness, and the
   comment says so.
3. Both render the matrix with `HARNESS_STABLE=1`. The workflow blocks the app's art, feed (raw.githubusercontent.com) and relay hosts in the
   runner's `/etc/hosts` (remote art falls back to bundled art or the title plate; game data is the bundled fixtures) and turns Reduce Motion on in the simulator. The
   harness drops animations (drifting key art and fades jump to their end state), pauses 0.6 s after layout settles, opens
   game pages with their updates already read (the 1 s read timer raced the shot), and Swift hashing is pinned so same-day
   games keep one order.
   - Matrix: library, game, updates, settings and upcoming screens.
   - Poses and sizes: every pose at std and AX5, plus AX3 in Closed and Tabletop only. That is 70 stills a side.
3a. `before-cache` (ubuntu, free) looks up main's stills for this PR: key is the UTC day, main's SHA and a hash of the harness folder. On a hit it publishes them as the `screens-before` artifact and `render` runs the after side only, saving about 15 macOS minutes of about 55 per push. On a miss both sides render, and the before side saves its stills for the PR's next push. Nothing about the compare changes.
4. `compare` diffs the two sets. It pushes the changed images to the `screen-diffs` branch, then writes the PR comment.
   - Only this workflow writes the branch. Each run adds a commit, and the comment links its images by that commit's SHA, so
     links in older comments and run pages keep working. Keep the branch: it is never merged, so the merged-only branch
     delete (#490) leaves it alone.
   - Each run adds about 5 MB, so `runs.txt` on the branch counts runs. On the 51st run the workflow starts the branch again
     as one commit holding only the current folders, and force-pushes it with a lease (a run that pushed meanwhile makes the
     reset fail rather than be lost). After a reset, images in comments from earlier runs stop loading once GitHub drops the
     old commits; an open PR gets working images again on its next push.
   - When one side writes no stills (it did not build), the comment says so instead of listing every screen as gone.
   - The comment names the main SHA it compared against.

Main is rendered fresh in every run rather than kept as stored reference images. The app shows dates relative to today, so
stored images go stale and would raise false alarms. Rendering both sides on the same runner image minutes apart avoids
that. The references still change only one way: by merging to main.

## Pass bar (Quinn and Iris, 12 Nov 2026)

- A pixel differs when any channel differs by more than 2 of 255.
- A screen has changed when any 48 x 48 px tile has more than 30 differing pixels, or when more than 0.02% of all pixels
  differ. Stills are 1 px per pt.
- A screen has also changed when its tappable-frames text differs, for example after a clipped word or a lost chip.
- When a screen shows as changed, Iris signs the UI and Quinn signs the behaviour, both from the comment's images.
- An unchanged screen needs no look, but unchanged does not mean signed. Release gates stay stills of the exact SHA from the Duo CI scenarios and Limrun (the Mac is retired),
  plus one whole-page still per pose.
- These still need a real-pose still from the Duo CI scenarios or Limrun, because the harness can't see them:
  - the real hinge position, and any frame claim about the hinge band (455-495) or the Tabletop fold (374-414)
  - the Tabletop system rail and toolbar
  - sheets and sheet bottoms, and navigation bar collapse
  - the status bar and video
  - scroll-edge fades, Reduce Motion states, and switching between light and dark
  - a game page's unread state ("Mark N read", the unread dot): stable mode opens game pages already read
  - anything that depends on remote art or the live feed: those hosts are blocked, so a regression there shows unchanged
- Harness images are only ever compared with harness images. Open portrait and Book have a known 44 pt leading shift
  against the Mac.

## Trial (next 3 UI PRs)

Run it side by side with the cloud reshoot (Duo CI scenarios). It passes when all three of these hold:

- every change the reshoot finds is in the list
- there are no more than 2 false alarms per PR
- the run takes under 10 minutes

If it passes, pick 2 follows: simulator stills per pose on CI with `-qaPose`
(`/mnt/project-files/qa/faster-screen-testing-research.md`).
