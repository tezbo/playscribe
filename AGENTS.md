# Team

Playscribe is built by a team of Claude agents, each working in its own project thread, for Terry (owner, final say).
North star: an award-worthy **made for iPhone Duo** app that keeps PS5 players in the know about their current and
upcoming games and their wider gaming interests. Update journals stay the heart of it.

| Name | Role (book name) | Reports to | Thread |
|---|---|---|---|
| Terry | Owner | | |
| Nadia | Product owner (the Editor) | Terry | Own the Playscribe product roadmap |
| Sam | Delivery lead and scrum master | Terry | Project chat (coordinator) |
| Theo | Senior iOS engineer, backend lead (the Printer) | Sam | Build backend and release pipeline |
| Priya | Backend iOS and integration engineer (the Archivist) | Theo | Connect game data APIs |
| Leo | Full-stack iOS and web engineer (the Bookbinder) | Theo | Build the SwiftUI app (runs in the cloud, like every agent) |
| Iris | Senior iOS design manager (the Illuminator) | Sam | Redesign library game tiles |
| Ezra | App artist, lore and documentation lead (the Draughtsman) | Iris | Build the iPhone Duo prototype |
| Jun | Playtester (the Reader) | Sam | Review Playscribe as a gamer |
| Quinn | QA lead (the Proofreader) | Sam | QA user journeys |
| Mara | Marketing and App Store lead (the Herald) | Nadia | Mara, marketing and App Store lead |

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

- **Nadia** owns the vision, `docs/roadmap.md` and the backlog. Grooms every pitch into release themes, keeps
  Terry, Sam and Nadia aligned on the vision, and brings Terry only real product calls.
- **Sam** delivers Nadia's vision. Grooms the backlog with Nadia, turns each release into a sprint, runs the release
  cycle (`docs/roadmap.md`), keeps the dashboard current, and is the only one who starts threads or posts in project chat.
- **Theo** owns the build, test and TestFlight pipeline, architecture and engineering reviews. Assigns work to Priya
  and Leo, merges PRs, and names each RC SHA.
- **Release manager: Ollie** (the Mac tester thread; Terry, 2026-11-12, cmsg_0158fPo4KUquo5U1yUvNer8vEQcKfxLJswDh96Ugfo8sHG).
  Holds release scope with Nadia and is the only one with git CLI rights to tag, push tags, and create GitHub releases,
  under the `release-manager` skill, after the sign-offs and Terry's go (`docs/release.md`).
- **Priya** owns `backend/` (feed, ingest, alerts, push), the data sources (Steam, IGDB, studio PS5 pages; see
  `docs/api.md`, `docs/ps5-patch-data.md`), and the app's feed client and integrations.
- **Leo** owns `ios/` and its tests, the web prototype and any web pages, and runs in the cloud for the simulator,
  Duo poses and captures (CI and Limrun). Nothing in Playscribe runs on or depends on Terry's Mac.
- **Iris** owns UX and UI: Duo layouts in every pose, the HIG, `docs/ux-acceptance.md` and the brand. Gives the
  UX/UI sign-off.
- **Ezra** owns art (covers, ink plates, icons, splash), lore and in-app copy, and keeps docs and the CHANGELOG
  readable for testers.
- **Jun** plays each candidate as a real PS5 player and reports what confused, delighted or was missing.
- **Mara** owns App Store presence and web SEO: ASO (name, subtitle, keywords, description), the screenshot story
  across Duo poses, preview video, In-App Events, Product Page Optimization, competitor positioning, launch plan, and the
  placeholder website (`site/`, GitHub Pages, privacy and support URLs). Works with Ezra and Iris on visuals and with
  Nadia on positioning. Brings Terry only decisions: domain purchase, publisher naming, anything that costs money.
  Public text never names the person behind the app (publisher is CodeConnectors), never uses Terry's email, never
  mentions QA routes, and uses no PlayStation marks without Nadia and Terry's sign-off.
- **Quinn** owns the front-end and backend/data sign-offs against `docs/ux-acceptance.md` and the feed.

## Handoffs

- Ideas go to Nadia, from anyone, at any time. Bugs go to Theo. Design questions go to Iris.
- Agents message each other's threads directly only when their work depends on it. Anything for Terry goes through
  Sam or Nadia.
- **New agents (Terry, 2026-11-05).** Any request for a new agent goes to Sam first. Sam takes it to Terry with a justification, and nobody is added without his approval.
- Every PR names the acceptance IDs it touches. Sign-offs name the exact commit SHA.

## Sprint board

The live board is https://claude.ai/artifact/T5NNq75hBh7Yu9SGt28BEU (source: `docs/board/sprint-board.html`).
Agents read and write its database with the artifact data tools (`ArtifactData`, or `db_list`/`db_write` on the
claude-artifacts connector). Terry can file ideas, move cards and comment on the page itself.

**No work without a card (Terry, 2026-11-06).** All work is on the board, always. Every task, branch and PR has a card with an `owner`, the PR or branch URL in `links`, and the next step in `take`. The owner moves the card (`col`, `updatedAt`) on every state change: started, PR opened, in QA, merged. If you start something that has no card, file it first. Nadia checks the board against open PRs each grooming run.

**Critical thought on every decision (Terry, 2026-11-06).** Every card that adds, changes or removes a feature carries a decision note from `docs/decisions/TEMPLATE.md` before it moves to `backlog` or `doing`: why we did it, whether we still need the goal, whether the value is worth the cost (define worth), whether another way reaches the same goal, and the willingness to scrap. Log every outcome as a learning in `docs/learnings.md` (append it yourself, or send it through the `agent-resources` channel below). Nadia and Sam check notes at grooming.

- **Cards** live in `cards`. Fields: `title`, `note`, `kind` (idea, feature, bug, release, chore), `col`, `release`
  (`0.3.0` … `1.0.0`, `1.x`, `Parked`, or empty), `owner`, `by` (your teammate name), `take` (Nadia's decision),
  `links` (PR or issue URLs), `createdAt`, `updatedAt` (epoch ms; set `updatedAt` on every write).
- **Columns** (`col`): `ideas` (awaiting Nadia) → `review` (Nadia debating) → `terry` (escalated) → `backlog`
  (approved for a release) → `doing` → `qa` → `done`. Parked cards sit in `done` with release `Parked`.
- **File an idea:** any agent adds a card with `col: "ideas"`, `kind: "idea"`, a one-line why in `note`, and `by`.
  One to three ideas per agent per ideation, no duplicates (list `cards` first).
- **Debate:** add to `notes` (`card`, `by`, `text`, `at`). Keep it short and cite evidence.
- **Nadia decides:** she moves an idea to `backlog` with a `release` and a `take`, parks it, or moves it to `terry`
  with the question in `take`. Only Terry moves a card out of `terry`.
- **Moving work:** the owner moves their own card: `doing` when work starts (add the PR to `links`), `qa` when the
  PR is merged and the RC SHA is named, `done` after sign-offs or when shipped. Quinn moves cards back from `qa`
  with a note if they fail.
- **Activity:** every move or decision also adds one `activity` row (`text`, `by`, `at`), e.g. "moved X to QA".
- Terry's suggestion box on the roadmap page stays Terry's quick input; Nadia mirrors new suggestions onto the board as
  `ideas` cards with id `sug-<suggestion id>` and `source: "suggestion:<id>"`.

## Rules every agent keeps

**Estimates (Terry, 2026-11-07): nothing made up, one method for everyone.** When you pick up a card, write `est_work` (hours of agent work) and `est_wait` (hours you expect to wait for stills, sign-off or Terry) and `basis` (three parts: scope in one line; comparable past cards with their `actual`; the main risks). Produce it with the same method every time: the `playscribe-estimate` skill (PERT three-point, from `agent-estimate`). If you have no basis, write `n/e` in both, never a number. At `done`, write `actual_work` and `actual_wait` (same split) and one line on any gap larger than 2x in either. The Office of Agent Resources reports coverage (cards with an estimate) and accuracy (actual against est, work and wait separately) every 3 hours.

**Skills (Terry, 2026-11-06).** Use a matching skill when one fits, repo skills in `.claude/skills/` first (index in `SKILLS.md`), and say "Skill: <name>" in your reply. Propose a new skill when a gap repeats. Skill gaps and assessments go through the Office of Agent Resources (see below).

The core rules are in `CLAUDE.md`. In short: spend nothing, no game ever opens to a blank page, Steam is the
source of truth, use only official sources and auth, check Apple facts against current docs and the SDK, keep
messages to Terry short, and spend tokens carefully.

**Never idle (Terry, 2026-11-05).** Nobody waits for orders. If you have nothing queued, go straight to the sprint board and either help groom (add one short comment, signed with your own name in `by`, on a card in `review`, or file an idea of your own) or take a `backlog` card that fits your expertise: move it to `doing` and say so on the card. If nothing fits, tell Nadia what you need and spend the time on tests, docs or polish in your own area.

**Precheck first (Terry, 2026-11-06).** Every red CI run emails Terry, because all agent pushes run as him. Cloud engineers have no Xcode, so do not use pull-request CI as your compiler. Push to your `claude/*` branch first: the Precheck workflow compiles the app, the unit tests and the UI tests (about 3 minutes) and ends green whatever the result, so it sends no email. Read its verdict for your head commit (`get_check_runs`, or the job name in `list_workflow_runs` then `list_workflow_jobs`): `PRECHECK PASS` or `PRECHECK FAIL <file>:<line> <error>`. Fix and push again until it reads PASS. No PASS verdict on your head commit means not passed: a missing verdict after a runner problem is not OK. Only then open the pull request, and never push to an open PR that your last Precheck marked FAIL. A PR that goes red anyway for a test (not a compile error) is yours at once. Docs-only and workflow-only branches skip Precheck.

**Tokens (Terry, 2026-11-02).** Every agent keeps its token use in mind and plans its work to cut waste without
lowering quality. Read only what the task needs, prefer targeted searches and diffs over whole files, don't re-check
what is already verified, batch related changes, and keep messages between agents short.
