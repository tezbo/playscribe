# tools/estimate

Estimates from our own recorded actuals. The method is in `.claude/skills/playscribe-estimate/SKILL.md`.

- `estimate.py card --shape <backend|tooling|ui_fix|feature|copy> "<scope>"`: comparable past cards, a suggested PERT, the agent-estimate cross-check and the wait range for the shape.
- `estimate.py calibrate --cards <dir>`: rebuilds `history.json` from an export of the board's `cards` collection (one JSON file per card). A card's shape comes from its `shape` field, or else from `shapes.json`.
- `estimate.py backtest [--sprint S1]`: leave-one-out accuracy of each method.

Backtest on 3 Dec 2026 (52 cards with usable actuals):

| Method | Sprint 1 (9 cards) | All history (29 cards) |
|---|---|---|
| agent-estimate prior alone | 2.10x off, 4/9 within 2x | 1.73x off, 17/29 |
| comparables alone (this tool) | 1.65x off, 7/9 | 1.76x off, 18/29 |
| estimate on the card (anchored PERT) | 1.50x off, 7/9 | 1.50x off, 19/29 |

Wait: the shape range (p10 to p90) held 7 of 9 actual waits in Sprint 1, and 33 of 43 across all history.

## Grooming and backfill (4 Dec 2026)
- `backfill.py --cards DIR --out FILE [--ci]`: `cycle_h` (first linked PR opened to last merged, work plus waiting, not actual_work) and `ci_h` per done card, from the PRs named on the card. Read-only: it writes a JSON file, never the board. On 3 Dec it found 183 done cards (the board had actuals on 52).
- `groom.py ready --cards DIR [--col backlog,todo,doing] [--sprint S2]`: Definition of Ready. Lists each card missing acceptance criteria, why or epic, shape, est_work or est_wait. Exit 1 if any.
- `groom.py size --cards DIR --sprint S2 [--capacity 72]`: per owner, the sum of est_work (and with wait) against the 72 h sprint. Cards without an estimate are counted, not guessed.
- `groom.py stale --cards DIR --since 2026-12-28`: open cards whose PR merged, done cards with no `actual_work`, merged PRs whose `Card:` line is no card's id (with the ids it could mean), and PRs idle over 48 h. Run it after your PR merges.
- `groom.py find --cards DIR --id bug-278`: the full id and title of the card an id starts. More than one is an error, so a write never lands on the wrong card.
- `groom.py unsized --cards DIR [--hours 2]`: ready or doing cards with no usable `est_work` two hours after they were made.

Cycle time is a poor target for a point estimate: across 176 cards a median by card type is 3x off (about 30% within 2x), because it runs from 1 minute to 390 h. Use it for the wait range, not for est_work.

## card_check.py: no card, no merge

`python3 tools/estimate/card_check.py --body-file <PR body file, or - for stdin> --cards <board cards export dir> [--exempt-l0]`

Exit 0 passes. Exit 1 prints `FAIL no-card: ...` (the body names no card, or the card is not on the board) or `FAIL no-estimate: ...` (the card's `est_work` is empty, not a number of hours, or `n/e` with no reason). The card is the id on a line `Card: <id>` in the PR body. Tests: `python3 -m unittest tools/estimate/test_card_check.py` from `tools/estimate`.

## body_check.py: what the gate runs

The gate checks the PR body only (CI cannot read the board). `python3 tools/estimate/body_check.py --body-file <PR body file, or - for stdin> [--exempt-l0]`. The body needs a line `Card: <board card id>` and a line `Estimate: <number> h` or `Estimate: n/e: <reason>`. Exit 1 prints `FAIL card-line: ...` and or `FAIL estimate-line: ...`, naming the line to fix. Nadia audits the estimate against the board weekly. `card_check.py` above stays for a person who has a cards export. Tests: `python3 -m unittest test_body_check` from `tools/estimate`.
