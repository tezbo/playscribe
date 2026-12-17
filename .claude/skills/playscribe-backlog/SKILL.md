---
name: playscribe-backlog
description: Use when adding, grooming, sizing or moving any Playscribe board card, planning or closing a sprint, changing the roadmap, or when a freeze or a wait begins. Sets the one structure (vision, version, epic, user story, then sprint tasks and bugs), the three-sprint version clock, the entry rule for a sprint, and what the product owner publishes at each sprint end.
---

# Playscribe backlog

Terry's structure (18 Dec 2026). The product owner (Nadia) owns it; every agent follows it when touching a card.

## The order

1. **Vision.** One, at the top of the roadmap: bring lapsed players back the moment their game updates on PS5, and give studios a reason to want Playscribe. Every epic is judged against it.
2. **Version.** One or more whole, tested epics that move the vision forward. A new version every 3 sprints. An unfinished epic moves whole to the next version; it never ships half.
3. **Epic.** A set of complete user stories. It carries its evidence of user value (Jun's sessions, TestFlight feedback, Terry's Duo reports, coverage data) and a priority score: value x reach x evidence / effort, each 1 to 5. Thin evidence scores low and says so.
4. **User story.** "As a player, I ...". One usable function. Shows size, status and sprint.
5. **Sprint.** 72 hours. Holds stories, bugs and tasks sized to fit it.

## Card rules

- `kind` is `story`, `bug` or `task`. Nothing else.
- `epic` is an epic card id. A bug or task may say `none`; a story may not.
- Columns: `backlog`, `ready`, `doing`, `review`, `terry`, `done`, plus `ideas` and `archived`. Epic cards alone sit in `open`. No others.
- **Sprint entry:** a card enters a sprint only with an epic (or `none`), acceptance ("done when"), and `est_work`, `est_wait`, `basis` from the `playscribe-estimate` skill. No size, no sprint.
- **Doing is true:** a card is in Doing only while its owner is working on it now. A teammate's "Next:" names their Doing card.
- A bug card names `introducedBy`.

## Sprint goal

Every sprint states one goal in plain words, with no team shorthand: the value every teammate is working to, the version it belongs to and which sprint of three it is, why it moves that version, and three or four "met when" checks. The same text goes on the sprint card (`why`, `goal_version`, `goal_met_when`), the roadmap's sprint line and the review page.

## Largest text (AX5) in proportion

Terry, 18 Dec 2026. Largest text stays in the release gate, unchanged. A PR shoots at AX5 only the poses it touches; a change to a shared component (a font role, chips, a stage plate, the rail, a shared card) touches every pose and screen that uses it. The screen-diffs compare keeps running on every UI PR. A cut or covered page is a bug and ranks high. Largest-text polish that is neither ranks by player value like any other card; it never jumps the queue because of its text size.

## Grooming, twice a sprint (day two and at the close)

1. Re-score any epic whose evidence changed. Re-rank. Use `product-management:roadmap-update` for the reasoning when something moves between versions.
2. Split or write stories for the next sprint with `product-management:write-spec` when a story has no clear "done when".
3. Size with `playscribe-estimate`. Fill the next sprint with `product-management:sprint-planning`, to the hours the last sprint really delivered.
4. Add a dated line to the roadmap's grooming log: what moved and why.

## Sprint end

1. Record actuals on every Done card. Close the sprint card. Open the next one in the same turn.
2. Regenerate the roadmap from the board and publish it. Update the version's line if an epic finished or moved.
3. Review page for Terry (`product-management:stakeholder-update` shape; numbers with `product-management:metrics-review`): goal met or not, what shipped per epic, what moved, before and after for players.
4. Retro, then the tool sourcing pass below. Each teammate's lines (at most three) include the skill they improved this sprint and what it changed in their work.
5. Every third sprint: version review. Each epic whole and tested, Terry's go, next version's epics confirmed.

## Rule zero: read at the start, assessed at the end

The one copy of the team rules is the team rules page (linked in `AGENTS.md`). At every sprint start, every teammate and the coordinator reads it and acknowledges it, naming the rule they are weakest on and one skill to improve; the product owner logs the acknowledgements on a sprint card and on the page. At every sprint end, the review carries an assessment of every rule group: followed or broken, with evidence, a lesson for each break, and a change with an owner so it is kept next time. Each teammate's weakest rule is checked first. Evidence means a link (a PR, a sign comment, a card, a dashboard row or a message); a claim with no link counts as not shown. Nobody marks their own rules alone: each self-assessment is checked by one other teammate before the review. Anyone who has not acknowledged by the end of the sprint's first day is raised as a blocker with a named owner and picks up no new card until they do. A fix that makes an existing rule work is not a rule change and does not count toward the retro's three.

## A freeze is never idle

When a freeze or a wait for a cut begins, next-sprint cards start on branches at once and merge after the tag. When the full release gate is PASS on the frozen head (Quinn's PASS, coverage not fallen since the last beta, and the product owner's walkthrough), cut the beta then; never wait for the clock.

## Tool sourcing, every sprint end, 20 minutes

1. Search the skill, plugin and connector registries for: iOS, Swift, CI, QA, release, analytics, game data, design.
2. Shortlist at most 3 against the retro's three biggest pains.
3. Run `decision-review` on each. Free only, none of Terry's accounts; read a community plugin in full first. Money or his accounts go to Terry with a default.
4. Trial one for a sprint. Log adopt or reject in `docs/learnings.md`.
5. Monthly: remove what went unused for two sprints.
