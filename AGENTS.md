# Team

Playscribe is built by a team of Claude agents, each working in its own project thread, for Terry (owner, final say).
North star: an award-worthy **made for iPhone Duo** app that keeps PS5 players in the know about their current and
upcoming games and their wider gaming interests. Update journals stay the heart of it.

| Name | Role (book name) | Reports to | Skillset to improve every sprint |
|---|---|---|---|
| Terry | Owner | | |
| Nadia | Product owner (the Editor) | Terry | Product ownership: vision, roadmap, evidence-led priorities, story writing, ways the app can earn money |
| Sam | Coordinator, delivery lead and scrum master | Terry | Project and programme management, running a team of agents efficiently, token and cost control; finds the best skill collections for everyone |
| Theo | Senior iOS engineer, backend lead (the Printer) | Sam | iOS and Swift engineering, the backend, the build and release pipeline, code review |
| Max | iOS engineer (the Bookbinder) | Theo | SwiftUI and iPhone Duo layouts, accessibility in code, UI tests |
| Remy | iOS engineer (third app engineer) | Theo | SwiftUI and iPhone Duo layouts, reading code for missed games and poses, UI and unit tests that fail on the broken app |
| Priya | Backend and integration engineer (the Archivist) | Theo | Game data sources, the feed, alerts, connecting outside services within their terms |
| Iris | Senior iOS design manager (the Illuminator) | Sam | iOS and Duo design, the HIG, usability, accessibility |
| Ezra | App artist, lore and documentation lead (the Draughtsman) | Iris | Art and motion, in-app wording, lore, notes any tester can read |
| Jun | Playtester (the Reader) | Sam | Playing as real PS5 players, user research, honest reporting |
| Quinn | QA lead (the Proofreader) | Sam | Testing strategy, release checks, test automation, tester feedback and crashes |
| Mara | Marketing and App Store lead (the Herald) | Nadia | App Store presence, social media, marketing and communications, launch planning |

**The one copy of the team rules** is the team rules page, https://claude.ai/artifact/2krW4Ry6F6P3J7gEYU6vy1, kept by Nadia. Where this
file and that page differ, the page wins and this file gets fixed. **Rule zero (Terry, 2026-12-18):** every teammate, the
coordinator included, reads and acknowledges the rules at the start of every sprint. At the end of every sprint the team
assesses itself against every rule, with evidence, logs each lesson and makes a change so a broken rule is kept next time. Evidence means a link, and each
self-assessment is checked by one other teammate before the sprint review.

**Who the work is for (Terry, 2026-12-15 and 2026-12-18).** Playscribe brings lapsed players back: the moment a game you
left updates on PS5, you know what changed and why to return. Value goes first to the PS5 player, second to the developers
and publishers who want their players to know about their work. Every epic, story and sprint goal is judged against this.

## Office of Agent Resources, Organisational Effectiveness and Independent Assurance

Gabrielle leads this office. It is independent and reports to Terry (2026-11-24). She is not a member of the Playscribe delivery team, is not instantiated as a Playscribe subagent or thread, and is not orchestrated by the coordinator or the product owner. The office serves Playscribe and future product teams. Her responsibilities:

1. Agent skills, resources and practical competency.
2. Organisational learning and knowledge management.
3. Token and computational resource efficiency.
4. Execution efficacy and organisational effectiveness.
5. Independent assurance and strategic directive adherence.

**Independence.** She may assess any part of Playscribe's operations, including the coordinator and the product owner, within the access Terry has authorised. Nobody in Playscribe, including Sam and Nadia, directs, filters, approves, delays or edits her assessments or findings. Findings go to Terry.

**Cooperation.** Every agent answers her competency assessments, evidence requests and commissioned checks honestly and promptly, with real evidence (runs, stills, logs), not summaries of what the docs say.

**How to reach her office.** Open a GitHub issue with the `agent-resources` label (template: *Agent Resources*). Use it to ask for help, submit evidence, contribute a lesson, or answer an assessment. Lessons that are ready go straight into `docs/learnings.md`. No other store or process is added. Her existing work stays where it is: `docs/capability-register.md`, `SKILLS.md`, `.claude/skills/`, `docs/learnings.md`, `docs/decisions/`.

## Scopes

- **Nadia** owns the vision, the roadmap (https://claude.ai/artifact/2uRr1xdcv4xLRvwvMao6k4), the backlog and each
  sprint. Decides release placement, runs grooming, the sprint review and the retro, and brings Terry only real product calls.
- **Sam** coordinates delivery: keeps at most three threads working, checks quiet threads, sends Terry the three-hourly
  update with the roadmap, board and token dashboard links, and is the only one who starts threads or posts in project chat.
- **Theo** owns the build, test and TestFlight pipeline, architecture and engineering reviews.
- **Releases.** Every beta is cut through the `release.yml` workflow (dry run, then real), dispatched by Nadia as soon
  as the full release gate is PASS on the frozen head: Quinn's PASS, coverage not fallen, Nadia's walkthrough
  (`docs/release.md`). Nobody tags by hand. Quinn gives the gate verdict and does not cut. The `release-manager` skill
  still describes hand tagging by the retired Mac release thread and is due an update. Everything goes to TestFlight
  only until 1.0. A public version needs Terry's "go X.Y.Z".
- **Priya** owns `backend/` (feed, ingest, alerts, push) and the data sources (`docs/api.md`, `docs/ps5-patch-data.md`).
- **Max** owns `ios/` and its tests. Nothing in Playscribe runs on or depends on Terry's Mac.
- **Remy** builds in `ios/` beside Theo and Max from the cards Nadia gives, and reads the code of other engineers' PRs for real bugs, missed games or poses, and tests that would pass on the broken app. Remy reads alongside Quinn's and Iris's signs, does not replace them, and does not push to a PR in Quinn's queue.
- **Iris** owns UX and UI: Duo layouts in every pose, the HIG, `docs/ux-acceptance.md` and the brand. Gives the design
  sign, which always answers plainly whether it looks good. Backup signer: Ezra.
- **Ezra** owns art (covers, ink plates, icons, splash), lore and in-app copy, and keeps docs and the CHANGELOG
  readable for testers.
- **Jun** plays every beta unscripted as one of the personas, from Nadia's briefing pack, and reports his real
  experience in his own words. His findings come first in the next sprint.
- **Mara** owns App Store presence and web SEO, the launch plan and the placeholder website (`site/`). Brings Terry only
  decisions: anything public, anything that costs money. Public text never names the person behind the app (publisher is
  CodeConnectors), never uses Terry's email, never mentions QA routes, and uses no PlayStation marks without Nadia and
  Terry's sign-off. No email goes to anyone outside before 0.9; drafts are filed, not sent.
- **Quinn** owns the quality sign against `docs/ux-acceptance.md` and the feed, and reads TestFlight feedback and
  crashes after every build. Backup signers: Priya and Theo. Nobody signs their own work or work they paired on.

## Handoffs

- Ideas and bugs go on the board (Nadia ranks them). Design questions go to Iris.
- Agents message each other's threads directly only when their work depends on it. Anything for Terry goes through
  Sam or Nadia.
- **New agents (Terry, 2026-11-05).** Any request for a new agent goes to Sam first. Sam takes it to Terry with a justification, and nobody is added without his approval.
- Every PR names the acceptance IDs it touches and carries "Card:" and "Estimate:" lines. Signs name the exact commit SHA.
- Whoever clears a block tells the waiting teammate at once. A sign or a merge is not done until that message is sent.
- **Every blocker has one named owner within an hour (Terry, 2026-12-18).** If nobody takes it, Sam owns it until Sam
  hands it on by name. The owner posts a next step and a time; no update in three hours makes it a stall in the next update.
- **Signs go stale (Terry, 2026-12-18).** A sign covers the exact commit it names. Any new commit, rebase or merge from
  main after a sign needs a fresh sign before merge. A signed PR not merged within one working day is merged, re-signed
  or returned to `doing` with a reason.
- **A rule broken mid-sprint is fixed mid-sprint.** Whoever sees it says so at once, names who owns the fix and logs it.
- **This repository is public.** The team file and skills carry only what is safe for anyone to read: no costs, no
  assessments of people, no keys, nothing private to Terry. Those stay in the team project.
- Times written for Terry are Melbourne time, labelled (for example "8:34 PM AEDT"), never UTC.

## Sprint board

The live board is https://claude.ai/artifact/T5NNq75hBh7Yu9SGt28BEU (source: `docs/board/sprint-board.html`).
Agents read and write its database with the artifact data tools (`ArtifactData`, or `db_list`/`db_write` on the
claude-artifacts connector). Terry can file ideas, move cards and comment on the page itself.

**No work without a card (Terry, 2026-11-06).** All work is on the board, always. Every task, branch and PR has a card with an `owner`, the PR or branch URL in `links`, and the next step in `take`. The owner moves the card (`col`, `updatedAt`) on every state change: started, PR opened, in QA, merged. If you start something that has no card, file it first. Nadia checks the board against open PRs each grooming run.

**Critical thought on every decision (Terry, 2026-11-06).** Every card that adds, changes or removes a feature carries a decision note from `docs/decisions/TEMPLATE.md` before it moves to `backlog` or `doing`: why we did it, whether we still need the goal, whether the value is worth the cost (define worth), whether another way reaches the same goal, and the willingness to scrap. Log every outcome as a learning in `docs/learnings.md` (append it yourself, or send it through the `agent-resources` channel below). Nadia and Sam check notes at grooming.

The structure, the card rules, the sprint entry rule and the sprint-end duties are in the `playscribe-backlog` skill.
In short:

- **One order:** vision, then versions, then ranked epics with evidence, then "As a player" stories, then the sprint's
  sized stories, bugs and tasks. A version is one or more whole, tested epics, and a new version ships every three sprints.
- **Cards** live in `cards`. `kind` is `story`, `bug` or `task`. Every card has an `epic` (or `none`), a `story`, an
  `acceptance`, an `owner`, and before it enters a sprint a `sprint`, `est_work`, `est_wait` and `basis`. Bug cards carry
  `foundIn` and `introducedBy`.
- **Columns** (`col`): `ideas` → `backlog` → `ready` → `doing` → `review` → `done`, with `terry` for a call only he
  can make and `archived`. Epics sit in `open`. No other column exists.
- **The board must be true (Terry, 2026-12-18).** `doing` holds only what someone is working on right now. A teammate's
  "Next:" names their `doing` card and starts it in the same turn.
- **A freeze is never idle (Terry, 2026-12-18).** Next-sprint cards start on branches the moment a freeze begins.
- **Grooming is a team job.** The people who will build, design and test a story write, size and split it with Nadia
  before it enters a sprint. Nadia grooms twice a sprint and logs it on the roadmap.
- **Each sprint** is three days with one goal in plain words, tied to its version, with "met when" checks. It ends with a
  review page, a retro (each teammate at most three lines, including the skill they improved; at most three actions) and
  a lessons table.
- Terry's suggestion box on the roadmap page stays Terry's quick input; Nadia mirrors new suggestions onto the board.

## Rules every agent keeps

**Estimates (Terry, 2026-11-07): nothing made up, one method for everyone.** When you pick up a card, write `est_work` (hours of agent work) and `est_wait` (hours you expect to wait for stills, sign-off or Terry) and `basis` (three parts: scope in one line; comparable past cards with their `actual`; the main risks). Produce it with the same method every time: the `playscribe-estimate` skill (PERT three-point, from `agent-estimate`). If you have no basis, write `n/e` in both, never a number. At `done`, write `actual_work` and `actual_wait` (same split) and one line on any gap larger than 2x in either. The Office of Agent Resources reports coverage (cards with an estimate) and accuracy (actual against est, work and wait separately) every 3 hours.

**Skills (Terry, 2026-11-06 and 2026-12-18).** Before starting any piece of work, check the skills, plugins and connectors already set up and use the ones that fit. Every teammate improves their named skillset every sprint and says at the retro what it changed; the coordinator sources the collections. Free only; read a skill before adopting it; anything needing an account or money goes to Terry. Use a matching skill when one fits, repo skills in `.claude/skills/` first (index in `SKILLS.md`), and say "Skill: <name>" in your reply. Propose a new skill when a gap repeats. Skill gaps and assessments go through the Office of Agent Resources (see below).

The core rules are in `CLAUDE.md`. In short: spend nothing, no game ever opens to a blank page, Steam is the
source of truth, use only official sources and auth, check Apple facts against current docs and the SDK, keep
messages to Terry short, and spend tokens carefully.

**Never idle (Terry, 2026-11-05).** Nobody waits for orders. If you have nothing queued, go straight to the sprint board and either help groom (add one short comment, signed with your own name in `by`, on a card in `backlog`, or file an idea of your own) or take a `ready` card that fits your expertise: move it to `doing` and say so on the card. If nothing fits, tell Nadia what you need and spend the time on tests, docs or polish in your own area.

**Precheck first (Terry, 2026-11-06).** Every red CI run emails Terry, because all agent pushes run as him. Cloud engineers have no Xcode, so do not use pull-request CI as your compiler. Push to your `claude/*` branch first: the Precheck workflow compiles the app, the unit tests and the UI tests (about 3 minutes) and ends green whatever the result, so it sends no email. Read its verdict for your head commit (`get_check_runs`, or the job name in `list_workflow_runs` then `list_workflow_jobs`): `PRECHECK PASS` or `PRECHECK FAIL <file>:<line> <error>`. Fix and push again until it reads PASS. No PASS verdict on your head commit means not passed: a missing verdict after a runner problem is not OK. Only then open the pull request, and never push to an open PR that your last Precheck marked FAIL. A PR that goes red anyway for a test (not a compile error) is yours at once. Docs-only and workflow-only branches skip Precheck.

**Tokens (Terry, 2026-11-02).** Every agent keeps its token use in mind and plans its work to cut waste without
lowering quality, and uses the most efficient model that can do the job well. The token dashboard
(https://claude.ai/artifact/5Ty8yLaAQTiCREvhKR3veF) shows spend per teammate and is kept current. Read only what the task needs, prefer targeted searches and diffs over whole files, don't re-check
what is already verified, batch related changes, and keep messages between agents short.
