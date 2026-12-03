---
name: playscribe-estimate
description: Use when picking up, sizing or closing any Playscribe board card or PR, or when asked how long something will take. Produces est_work, est_wait and basis the same way for every agent, using PERT anchored on comparable past cards (tools/estimate/estimate.py) with agent-estimate as a cross-check, and records actual_work and actual_wait at Done. Never a guessed number; write n/e when there is no basis.
---

# Playscribe estimate

One method for every agent (Terry, 2026-11-07): nothing made up. Fields on the card: `est_work`, `est_wait`, `basis`, then `actual_work`, `actual_wait`.

## Method (from Sprint 2, 3 Dec 2026: our own actuals first)
Why the change: agent-estimate 0.10.0 gives one fixed PERT per task type whatever the scope says (every "coding" card is 25/50/90 min). On our recorded cards it was 2.1x off (median) in Sprint 1, with 4 of 9 within 2x. Estimates anchored on comparable past cards were 1.5x off, with 7 of 9 within 2x. So anchoring is the method, and `tools/estimate/estimate.py` makes it fast and the same for everyone.

1. **Scope** the card in one line and pick its **shape**: `backend` (feed, data, relay, push), `tooling` (CI, harness, scripts), `ui_fix` (app bug or polish), `feature` (a new app or cross-stack path), `copy` (words only). Write `shape` on the card.
2. **Run** `python3 tools/estimate/estimate.py card --shape <shape> "<scope>"`. It lists the 5 most similar past cards of that shape with their actual work, suggests O/M/P from them, prints the agent-estimate prior as a cross-check, and gives the wait range for the shape.
3. **Set O, M, P** in hours, starting from the suggestion and adjusting only for named differences ("adds an app path the comparables lacked: +1 h on M"). `est_work = (O + 4M + P) / 6`. Quote the range O to P too.
4. **`est_wait` is its own line:** use the tool's shape range (p10 to p90, median), for example `ui_fix` 1.5 to 28 h with a median of 3 h, and `backend` 0.1 to 8 h with a median of 0.7 h. It covers CI, stills and signs. Narrow it only with a cited reason, such as a known queue on the board.
5. **Reliability check:** the upstream notes treat work above a model's reliability threshold as risky (sonnet_5_5 30 minutes, opus_5_5 and fable_5_1 90 minutes of friction-adjusted work; these are MINUTES while `est_work` is in HOURS, so convert before comparing: 2 h = 120 min, which is over 30). If `est_work` exceeds it, split the card.
6. **`basis`:** the shape, the comparables the tool named with their actuals, your adjustments, the agent-estimate cross-check, and the main risks. The tool prints a starting line.
7. **No basis at all** (no comparables and nothing similar): write `n/e`. Do not invent a number.
8. **At Done:** write `actual_work` and `actual_wait` as hours with a number first (for example "0.6 h"), with one line on any gap over 2x. A card without numeric actuals teaches the tool nothing: only 52 of 243 cards with an actuals field had usable numbers on 3 Dec.
9. **At each sprint review** (Nadia): export the board's `cards` collection, run `estimate.py calibrate --cards <dir>` then `estimate.py backtest --sprint S<N>`, and commit the new `history.json`. Report the three accuracy lines (agent-estimate alone, comparables alone, the card's estimate) and the wait hit rate.

The agent-estimate CLI stays installed as a cross-check (Terry approved it 2026-11-07, cmsg_0158fPo4KUquo5U1yUvNer8vT8XLJkrPTdpVzVsqmyJmGH). Its flags are in `../agent-estimate/SKILL.md`.

Real excerpt of `agent-estimate estimate --format json --type config "Add AX3 variant of Closed CI shots to ios-ui.yml"` (engine 0.10.0), trimmed to the fields used:

```json
{
  "tasks": [
    {
      "base_pert": {
        "expected_minutes": 20.833333333333332,
        "most_likely_minutes": 20.0,
        "optimistic_minutes": 10.0,
        "pessimistic_minutes": 35.0
      },
      "effective_duration_minutes": 20.833333333333332,
      "review_overhead_minutes": 15.0,
      "estimation_category": "config",
      "modifiers": {
        "spec_clarity": 1.0,
        "warm_context": 1.0,
        "agent_fit": 1.0
      }
    }
  ]
}
```

## Install note
`pip install agent-estimate` was approved by Terry on 2026-11-07 (his message cmsg_0158fPo4KUquo5U1yUvNer8vT8XLJkrPTdpVzVsqmyJmGH, a reply to the coordinator's question about installing it). The upstream is vendored in `../agent-estimate/` (Apache-2.0, credited in `SOURCE.md`). The CLI's bundled priors come from a small set of upstream dispatches (`n=0` calibration observations applied here), so treat output as a consistent starting point, and let `actual_*` at Done be the real calibration.
