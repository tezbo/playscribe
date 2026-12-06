---
name: review-merge-handoff
description: Use when a Playscribe PR is ready for sign-off, when asked to review or sign a PR, or before merging. Covers who signs (Quinn front/back end, backups Priya and Theo; Iris design, backup Ezra), what a sign-off must contain, and merge conditions. Never merge red; irreversible steps need Terry's explicit yes.
---

# Review and merge handoff

**Requesting a sign-off** (author): PR number, head SHA, Precheck PASS, **the CI verdict for that SHA (green or red, with the run link)**, acceptance IDs touched, stills filenames (`five-pose-stills`), and what is "unshot". One message, batched.

The author posts the CI verdict every time they ask for a review, because reviewers often cannot read CI. Re-post it for that exact SHA if the head moves.

**Signing** (Quinn, Iris, Jun; backups Priya and Theo for QA, Ezra for design, whichever is free, never on a PR they wrote or paired on; Quinn and Iris spot-check backup signs): name the exact SHA; list what you opened (files, poses); give conditions as numbered items, blocking vs not; say "unshot" for anything inferred; state CI status or that you could not read it. Batch all feedback into one pass. Use `code-review` for diffs (see `playscribe-code-review`).

**Sign line (GitHub enforces it):** post the sign as a PR comment with one line of its own, `QA-SIGN <head sha>` (Quinn or a QA backup) or `DESIGN-SIGN <head sha>` (Iris or Ezra; UI PRs only). The `signs` status on the PR reads those lines for the current head SHA; a moved head voids them. See `docs/ci.md` (Sign gate).

**Merging** (Theo or the owner): needs a QA sign and, for UI, a design sign (owner or backup) on the current head SHA, and CI green. Re-sign if the head moves beyond the geometry already signed. Never merge red. Merge with `tools/merge-pr.sh <PR> <signed sha>` as its own command (it checks the head and the signs status, then squashes); edit the PR title or body before the signs, never after; delete only branches Terry has agreed to delete.

**Needs Terry's plain yes**: key copies to Cloudflare or any deploy, leftover branch deletion, TestFlight publishing, domain or money, any message sent outside the project.

Then move the board card (`qa` -> `done`) and end with `Next:`.

## Lanes
Docs-only PRs (L0: docs/, CHANGELOG.md, README.md) need no sign; source-data JSON keeps a QA-SIGN. A PR labelled `lane:copy` (copy-only, at most 5 files and 40 lines) needs QA-SIGN only. See docs/ci.md. After opening a PR, enable auto-merge if the repo allows it and park the thread.

