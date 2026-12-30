---
name: feed-state-check
description: Use before opening or merging any backend PR that changes ingest, notes parsing, export or the store, to run the change against a live Feed snapshot and catch coverage drops, lost releases or silently deleted note words.
---

# Feed state check

Run one command before you open or merge a backend change:

```sh
cd backend
npm run feed-state-check                                   # read-time changes (export, notes cleanup, store)
npm run feed-state-check -- --backfill game-a,game-b --since 2025-01-01   # parser or ingest changes: re-read those games first
```

The work folder (default `$TMPDIR/feed-state-check`, or `--work <dir>`) is wiped at the start, so the command refuses a folder that holds the repo or the current folder, and one that is not empty, not under the OS temp folder and not an earlier check's own folder.

What the command does:

1. It takes the live Feed snapshot from the `feed` branch. That snapshot gives it the live export (the "before") and the state database.
2. With `--backfill`, it re-reads those games' official posts on a copy of the database, the way a Feed backfill run does: the same sources at the normal rate.
3. It seeds the registry on the copy, offline, as the live Feed does at the start of every run, then exports it with your working tree (the "after").
4. It runs the live Feed's own guards on the "after": the data-quality rules (`feedProblems`: release rules, feed contract, PS Plus covers, every game has a release or a link) and the popular-list feed-file check. It prints `Feed guards: data quality N, popular games with no feed file N`.
5. It prints top-300 covered (covered only, and with allowed), games, releases, note lines, and note words for a fixed sample: every release of the top-300 index games. Games that lose words are listed with examples.
6. It counts every line that would leave the app and writes them all to `gone-lines.md` in the work folder.
7. It counts releases written differently though their stored data is the same, and says whether `SHAPE_STAMP` (`src/export.ts`) is raised.

It fails (exit 1) when any of these happen:
- releases are written differently and `SHAPE_STAMP` is not raised;
- top-300 covered drops;
- the release count drops;
- the sample loses words;
- a Feed guard fails (data quality or a popular game with no feed file). A PASS line means the Feed's Poll and coverage steps will pass on this export. Quinn's backend sign asks for the PASS line by name (ops-feed-guard-in-feed-state-check, after #1044 reddened five Feed runs).

A parser change can delete words while keeping every line, as #673 did ("the \[Fishing Festival] event" became "the \ event"). Counting words catches that; counting lines does not (lesson s1-parser-silent-deletion, bug-092).

**Raise the stamp.** A release's own date doesn't move when only the way we write it changes, so an app left open keeps the old lines until it is relaunched. Set `SHAPE_STAMP` to a time already past when the change publishes, and don't merge before that time. `test/shape.test.ts` fails on eight real updates for the same reason; once the stamp is raised, `UPDATE_SHAPE=1 npm test` records the new answer. #1146 and #1154 shipped without it.

**Read every line that leaves.** Open `gone-lines.md` and read all of it, not a sample, then attach it for the signer. #1154 went out on a sample and hid real fix lines (bug-266).

If words go on purpose, as with a cleanup that drops broken lines, read the listed lines first. Then rerun with `--accept-word-loss`, and quote the numbers in the PR body.

**Choosing games for a parser change:** pick ones whose posts use the shape you changed, and include the newest PS5 games first. Check that each fresh parse keeps every word that the stored notes had.

**Caveat:** the "before" was exported by main as of the last Feed run. A backend change merged since then shows up in the diff too.

It takes about 1.5 minutes without a backfill.
