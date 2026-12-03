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
