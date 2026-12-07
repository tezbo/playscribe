# Companion Tips (s-07-companion-tips-every-game)

Tips are one-line facts a player can act on, written by an agent from official patch notes. They are built and checked, and not shown yet: no app code reads them until the Companion ships ("built, switched off").

- Files: `backend/src/sources/tips/<gameId>.json`, `{ game, tips: [{ release, line, text }] }`.
- `release` is required: the id of a studio-verified release in the feed. `line` is the start of the one official note line the tip cites (at least 20 characters, matching exactly one line of that release). `text` is the tip, 160 characters at most.
- `npm run tips-check -- <feed dir holding v1/>` (backend) fails on a missing release id, a release not in the feed or not official, a cited line that matches zero or several lines, a PC-only line (the feed's `pcOnly` flag decides), a line cited twice, empty or long text, and the words we, our, will, soon, coming. Since Ezra's read on 7 Dec it also fails a named thing (a capitalised word after the first) that is not in the cited release's own text, and a tip that drops a condition (if, when, after, only, requires...) the cited line holds. A tip that handles a condition in other words says how in an optional `condition` field. It prints, per game, how many tips came from how many releases. Tests: `test/tips.test.ts`.
- Writer rules (Ezra, 7 Dec 2026): one tip cites one line; use the line's own verb, never a stronger one; no tip for a fix whose only point is "works as written"; plain, present tense, no promise. A game with nothing usable gets no file and shows the empty state.
- Tips are written once per new official release, never on every feed run. Backfill: newest 3 releases per game in top-300 rank order.
