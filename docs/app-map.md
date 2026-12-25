# App map (qa-09-app-map, first cut 25 Dec 2026)

One page for testers and engineers: each surface, how a player gets there, how to put a build there fast, and what proves it works. It points at the sources instead of copying them. Element ids and traps for Jun's tool sessions stay in project memory (jun-app-map). Acceptance IDs are from `docs/ux-acceptance.md`; a dash means no matching ID found yet, not that none exists.

Check News, World and the intro tour against open PRs before trusting those rows: they are changing in 0.8.

## Shape of the app

Four tabs (`AppTab`: library, updates, news, search) under `RootView`. A game opens as one game book (`GameBookView`, `GameBookParts`) with sections What's new, News, World, Companion, Gallery, My book. Poses come only from `DuoReader` (`Duo.swift`) and its reserved regions: Closed portrait, Closed landscape, Book, Open portrait, Open, Tabletop. Navigation stacks sit outside `ArrangementView`.

## Surfaces

| Surface | Reach it | Fast route (`-qaRoute`) | Proof that exists | ID |
|---|---|---|---|---|
| Splash, front cover | Cold launch, Closed | `cover[/one\|/<game>]` | Cover stills; `ReflectionTests` | J-2 |
| First run, intro tour | Fresh install | `first-run`, `tour/pick`, `tour/first`, `tour/pose/<p>`, `tour/outer` | Stills only; no UI test cites a tour ID | - |
| Library | Tab 1 | `library/<playing\|upcoming>`, `sort/…`, `genre/…` | `PoseParityTests`, `LibraryBackScrollTests`, `HeroMarksTests` | B-3, B-12 |
| Hero, catch-up deck | Top of Library | `one-update` … `many-updates`, `caught-up`, `long-hero/<g>` | `HeroMarksTests` | - |
| Add a game | Rail, + | `add`, `add/picked`, `add-via-search/<id>` | `AddConfirmBarTests`, `AddResultsAboveKeyboardTests` | A-1 |
| Alerts offer, keep current | Pinned in Library | `alerts`, `keep-current` | Unit tests only | N-1, N-9 |
| Updates tab | Tab 2 | `two-update/updates` | stills | U-1 |
| News tab, game News | Tab 3, game section | `news-quiet`, `news-error/<g>` | Unit tests and stills | R-7 |
| Search | Tab 4, Tabletop search | none direct | `SearchFieldTests`, `SearchAsideTests` | - |
| Game page | Tile, row, notification | `gamepage/<g>` | `GameOpensOnNewestTests`, `GameToGameTests`, `SectionBarTests` | G-4, R-7 |
| Update page, PS5 state | Row on game page | `release/<g>/<r>`, `ps5-state/<g>/<state>` | `ReleaseFeatureTests` | V-2, V-3, V-4 |
| Notes search | Update page | none | `PlayscribeUITests` (by name, no ID) | - |
| Companion, World | Game section | `companion-tips/<g>` | Unit tests; no pose test | - |
| Gallery, trailers, full-screen video | Game section, Closed cover | `trailer/<id>`, `video/<g>/<r>`, `video-blocked/…` | `GalleryVideoTests`, `FullScreenVideoTests`, `VideoUnavailableTests` | R-12, R-13, VB-3 |
| Coming back | Tile of a game on a break | `comeback/<g>[/…]` | `ComebackReasonLineTests` | - |
| Play status | Game page | `playstatus/<g>/<s>` | `StatusMenuLiveTests` | - |
| Notifications | Push, widget | `ask-notifications`, simctl push `*.apns` | `NotificationService` unit tests | N-3, N-4 |
| Settings, Outer display | Gear | `settings`, `settings/outer` | Stills | - |
| Share card, share link | Update page | `share-card/<g>/<r>` | Unit tests | - |

## Poses and what must hold in each

Closed 466 x 678; Book 867 x 635 (page left, update right); Tabletop 669 x 951 (upper half view-only, controls lower, trailing rail); Open portrait; Open. Same content and order in every pose (B-12). CI: `duo-poses`, `duo-scenarios`, `pose-stills`; shoot lists in the five-pose-stills skill.

## Automatic checks today

Typography guard, motion guard and copy-lint (CI "typography guard"), the pose source guard (new, below), `check-no-youtube-buttons.sh`, `check-inline-player.sh`, feed-state-check for backend PRs, Precheck compile and unit tests.

## Gaps found while mapping

1. About 110 of the 190 IDs in `docs/ux-acceptance.md` are cited by no test or QA script. Many are superseded (B-1, B-2, O-1 to O-6, T-6 to T-9) and some are probably tested without naming the ID, so read it as "unproven by name". The list is reproducible with the commands in the PR body.
2. The intro tour, Companion, World, Alerts offer and Updates tab have no UI test that names an ID. These are the 0.8 surfaces.
3. Search and Settings have no direct `-qaRoute`.
4. Nothing checks the "no source names, URLs or credits" rule (V-3); it is reviewed by eye. Link rows name a brand from the host (`JournalView` host table), so a check must allow that table.

## 0.8 surfaces: Quinn's walkthrough checklist

Proof column: "unit" = Swift unit tests (no Mac UI time), "stills" = Duo scenario stills read by a person, "none" = no automated proof yet. Open PRs (#1093, #1107, #1114) change several rows; recheck after they merge.

| 0.8 surface | QA route | Should prove (IDs in `docs/ux-acceptance.md`) | Proof today |
|---|---|---|---|
| Intro tour: pick games, first update, alerts card, pose prompt, outer cover step, flow | `tour/pick[/selected\|/empty]`, `tour/first[/<g>]`, `tour/pose/<prompt\|book\|tabletop>`, `tour/outer[/denied]` | s-tour-b-01 to s-tour-b-06 (section 2, first-run list); N-1 for the alerts card; G-4 in Tabletop; same blocks in every pose (B-12 spirit) | unit (`IntroTourTests`, `TourPickGamesTests`, `TourGamesTests`); pose behaviour none until #1114 lands |
| News tab and game News: lead story, rows with pictures | `news-quiet/<g>/<kind>` (kinds in `duo-ci-scenarios.sh`: busy, series), `news-error/<g>` | R-7 News bullet (s-news-rich-01/02): lead full width on the scrim, whole headline, one target, picture only from its own game; V-3 no source names | unit (`NewsLeadTests`, `NewsPicturesTests`, `NewsHeadlineCutTests`, `NewsFailureTests`); stills (`newslead`, `newsleadreel`) |
| News quiet line, series block | `news-quiet/<g>/series`, `news-quiet/<g>` | R-7 quiet-news bullet; series block and rows | unit (`NewsQuietTests`, `SeriesSearchTests`); stills (series, busy at std and AX5) |
| Companion: At a glance, premise, tips | `companion-tips/<g>`, `-qaCompanionFacts all\|modes` | Companion bullets under R-7; tips only when live and official on PS5 | unit (`CompanionFactsTests`, `CompanionModelTests`, `CompanionTipsTests`); no pose proof |
| World entries (small World page) | `gamepage/<g>` then World; dawnwalker has entries | No acceptance text found for World entries or the premise line. Quinn needs one before sign: Nadia to ask Iris or Ezra to add it | unit (`WorldReelTests` is the Tabletop reel only); entries none |
| Break page: reasons, "What this update brings" | `comeback/<g>[/bug\|/waiting\|/drifted\|/other][/major\|/hotfix\|/mixed]` | bug-173 and bug-214 bullets under section 2; reason sets which changes lead; "A year or more" counts every update | unit (`ComebackCaseTests`, `ComebackBug214Tests`, `ComebackReasonLineTests` is UI) |
| Alerts offer | `add-game-offer[/<g>][/pill]`, `alerts`, `alerts-denied`, `keep-current` | N-1 (asked in context, never at launch), N-7 pill 8 pt above the offer, N-9 | unit (`AlertsOfferWordingTests`, `EarlyAlertsOfferTests`, `TurnOnAlertsAffordanceTests`); stills |

Checks that need only Linux (this PR): the pose source guard and this doc. They need no Mac or Duo time.
