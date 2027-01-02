# PS5 patch data: sourcing and data model

Decided 2026-10-24 by the PS5 patching lead. This is the contract for the iOS app and the backend.

**Changed 2026-10-27 (Terry): Steam is the source of truth for updates.** Every patch or update a game posts on Steam is taken as released on PS5 too, unless we can confirm otherwise. The app shows such an update as "Released", alerts for it as soon as it lands, and links back to the Steam notes and, when one exists, the studio's PS5 page for that update. This replaces rule 3 below and the no-source-credits rule (links are now shown). "Unconfirmed" is kept only for a release the press reports and neither Steam nor the studio has. A PC version number is still never shown as a PS5 version.

## Sourcing decision

1. **Official sources only can mark something "On PS5".** Per game, keep a registry of the official channels: studio or publisher patch posts that name PS5, studio support centres, publisher newsrooms, and PlayStation Blog.
2. **PlayStation press (Push Square, PlayStation LifeStyle) is secondary.** It is often first with a PS5 version and download size. A press-only fact shows as "Reported", never as confirmed.
3. **Steam news is the source of truth for updates** (since 2026-10-27). A Steam patch post creates the PS5 row as `live` with verification `assumed`, unless the post says consoles get it later (`announced`, taken as `live` a week after the Steam post, dated from Steam, with no alert if that is over 72 h ago) or not at all (`notPlanned`), the game's Steam version is a separate PC port (`steamIsPcPort` in the registry: Sony and Square Enix ports such as Ghost of Tsushima), or the post predates the PS5 release. A PC version number or download size is never copied to PS5. PS5 builds carry their own version numbers.
4. **Sony's patch servers: not used.** The title-update lookup needs a request signature derived from a key taken out of console firmware. PlayStation's Software Usage Terms forbid getting around authentication safeguards and gaining unauthorised access to PSN services. This is closed and is not a question for Terry. Revisit only if Sony offers a partner programme.
5. **Also not used:** ProsperoPatches and similar trackers (private, bot-protected API), PlayStation Store pages (they have no game version), PSN APIs (they need NPSSO, which is ruled out), and any scraping that playstation.com terms s.10 bans.

**Fetching rules for the backend:** prefer RSS, Atom or JSON feeds. Respect robots.txt and each site's terms. Poll each source at most once an hour, with a descriptive User-Agent. If a site returns 403 to automated fetches, mark the source `manual` and don't work around the block.

**Verification** (still recorded, no longer shown as a tag): extraction can be automated, with Claude summarising the post into notes. A release reaches `official` when an official post (the studio's site, its Steam post, or the PlayStation Blog) says in so many words that the update is live on PS5, such as "now live on PC, PS5 and Xbox" (Terry, 2026-10-26: Unconfirmed should be the rare exception). A post that only names PS5, or says the PS5 version follows later, stays `pending` until a person confirms it, and is hidden from push notifications until then. A "PS5 controller" mention is not evidence. A backfill re-reads official posts already seen, so the rule also applies to old releases.

## How console patching works, and what the model has to handle

- Every PS5 patch goes through Sony certification, so the console usually trails PC by days, sometimes by weeks. A PC hotfix often never ships on PS5 on its own. It is folded into the next console patch. So one PS5 release can bundle several PC releases, and the model links them.
- The PS5 shows a game version in the form `XX.YYY.ZZZ`, for example `01.004.000`. Store that string exactly as the console shows it. Studio names like "Update 1.1" or "Patch 3" are display names, kept separately.
- Some games have a separate PS5 Pro build or Pro-only fixes. Treat these as notes flagged `ps5ProOnly` on a PS5 release, not as a separate platform.
- Silent updates exist: a version change with no announcement. Without Sony's servers we only catch them when the press reports them. Show them as `Reported`, with "No official notes" as their notes.
- Day-one patches are their own kind, because players on disc install them before they first play.

## Release kinds

| kind | What it means | How we classify it |
|---|---|---|
| `dayOne` | Patch that ships at or before launch | Published within 1 day of the platform release date |
| `hotfix` | Small, urgent fix with no new features | Studio says "hotfix", or fixes only, at most 7 days after the previous release |
| `patch` | Planned fix and balance release | Studio says "patch" or uses a numbered patch, with fixes and tuning only |
| `major` | Content or feature update | Studio calls it an update or expansion, or it adds content, modes or features |
| `silent` | Version changed with no announcement | Press reports it and no official post exists |

The studio's own label always wins. Store `kindBasis: "studio" | "inferred"` so we can audit the inferred ones.

## Data model

```swift
enum Platform: String, Codable { case ps5, xboxSeries, switch2, pc }

enum ReleaseKind: String, Codable { case dayOne, hotfix, patch, major, silent }

enum Trust: String, Codable { case official, secondary }

enum Verification: String, Codable {
    case official     // a person confirmed it against an official post that names this platform
    case reported     // press only
    case pending      // extracted automatically, not confirmed yet
    case assumed      // a Steam patch with no word on PS5, taken as out on PS5 too (2026-10-27)
}

struct Source: Codable, Identifiable {
    let id: String                 // "rebelwolves-news"
    let kind: Kind                 // studioSite, supportCentre, publisherNews, playstationBlog, steamNews, press
    let url: URL
    let feedURL: URL?
    let platforms: [Platform]      // what this channel covers
    let trust: Trust
    let fetch: FetchMode           // auto, manual
}

struct Game: Codable, Identifiable {
    let id: String                 // our slug
    let igdbID: Int
    let ps5TitleIDs: [String]      // "PPSA01234", one per region; stored for later, never queried
    let sourceIDs: [String]        // registry for this game
}

/// One update as the studio announces it (for example "Update 1.1").
struct Release: Codable, Identifiable {
    let id: String
    let gameID: String
    let displayName: String        // "Update 1.1"
    let kind: ReleaseKind
    let kindBasis: KindBasis       // studio, inferred
    let announcedAt: Date
    let notes: [NoteSection]       // grouped change list
    let sourceIDs: [String]
    let links: ReleaseLinks        // { steamNotes?: URL, ps5Page?: URL }: the Steam post, and the studio's PS5 page for this update
    let platforms: [PlatformRelease]
    // App-facing editorial fields, all optional. The backend may fill them; the app must cope with nil.
    let headline: String?
    let summary: String?
    let keyChanges: [String]?
    let video: URL?
    let videoNote: String?
}

/// Where and when that update is live on one platform.
struct PlatformRelease: Codable {
    let platform: Platform
    let status: Status             // live, announced, notPlanned, unknown
    let version: Field<String>?    // as the platform shows it: "01.004.000"
    let sizeBytes: Field<Int64>?
    let liveAt: Field<Date>?
    let bundles: [String]          // ids of PC-side releases folded into this console patch
    let verification: Verification // confirms the status (that the update is live on this platform); each Field keeps its own tag
}

/// Every fact carries where it came from.
struct Field<T: Codable>: Codable {
    let value: T
    let verification: Verification
    let sourceID: String
    let checkedAt: Date
}

struct NoteSection: Codable {
    let title: String              // "Combat", "Performance", "PS5"
    let items: [NoteItem]
}

struct NoteItem: Codable {
    let text: String
    let platforms: [Platform]?     // nil means every platform; set when an item is console-only or PC-only
    let ps5ProOnly: Bool
    let spoiler: Bool?             // hide behind a tap
    let note: Bool?                // a note, instruction or size: shown, never counted as a change (api.md)
}
```

## App rules

- **Released** (counts as new, raises the badge, alerts once): the PS5 `PlatformRelease` has `status == .live` and its `alert.style` is `standard` (verification `official`, `pending`, `assumed`, or `reported` on a release Steam or the studio has). Since 2026-10-27 the app shows no Unconfirmed, "Not confirmed on PS5", "Live on PC" or "PC only so far" wording for these. Since bug-152 (15 Dec 2026, Jun's beta 4 report) the words say how we know: a row the publisher hasn't confirmed (`assumed`, `pending`, or live only because PC has it) reads "Likely on PS5", as the comeback page does (bug-141), and the comeback page counts it apart from PS5 updates; `official` and `reported` read "Out on PS5". It still counts as released, alerts and raises the badge the same. The update page's Details Status row adds one plain sentence (Iris): official "Out on PS5. The publisher confirms it.", pending "Likely on PS5. The publisher’s post doesn’t name PS5 yet.", assumed "Likely on PS5. The publisher posted this update for PC and hasn’t mentioned PS5."; reported stays "Out on PS5" beside its "Reported as" number.
- `PlatformRelease.verification` is about the status only. A press-only size or version on an officially confirmed release does not downgrade it: the release stays On PS5 and that field shows a "Reported" tag. Example: Dawnwalker 1.1 is On PS5, and its size is tagged Reported.
- **Press only**: live, verification `reported`, and the release has no `links`. The feed gives it no `alert` and no push is sent. The app shows it on the game page and in its list only, as "Reported on PS5" (with "Reported as <n>" when the press gave a number): never on the hero, never unread, never in the Updates tab. If Steam or the studio later has it, it is Released and alerts once. Hidden from 0.5.0 until bug-178 (18 Dec 2026, product owner's call: V-4 and the press rule above say show it, tagged), when 14 games read "No PS5 updates found yet" though the feed held their rows.
- **Coming to PS5**: a PS5 `PlatformRelease` with `status` of `announced` (the studio said consoles get it later). Releases with no PS5 row at all (PC ports, posts before the PS5 release) are not PS5 updates.
- **Not coming to PS5**: `status == .notPlanned`, and only when an official post says so.
- Each release links back to where its notes came from: `links.steamNotes` (the Steam post) and `links.ps5Page` (the studio's own PS5 page for that update, when one is found: an official post that names PS5, or a PS5 or console link in the Steam post). Terry, 2026-10-27; this replaces the earlier no-source-credits rule.
- A release alerts at most once on the user's platform: the standard alert as soon as its PS5 row is live, including a Steam patch taken as out on PS5. A press-only report earns none. A later confirmation does not alert a second time. The feed's `PlatformRelease.alert` says which alert a PS5 row earns.

## Registry file

`registry.json` (next to this spec, and in the repo as `backend/src/sources/registry.json`) holds the shared feeds (PlayStation Blog and the press) and a source list for each game. Each source has `kind` (`rss`, `html`, `steamNews` or `pressIndex`, a press site's paged list of update articles whose matching articles are opened for their facts), `url`, `platforms`, `trust`, `fetch` (`auto` or `manual`) and `ps5Signal`. A `ps5Signal` of `always` means everything in the feed is about PS5, though shared feeds still have to match the game by name. A value of `explicit` means a post counts for PS5 only when its text names "PS5" or "PlayStation 5". The `igdbId` and `ps5TitleIds` fields are filled from the catalogue. A press article that gives the day an update is due ("due out on 10th December") leaves the PS5 row `announced` and reported, dated to that day; the row goes live once the day is over (20:00 UTC) and sends no alert, because nobody has yet reported it out (bug-317). Dawnwalker's site blocks automated fetches, so it is `manual`. A game's `aliases` are the other names the press uses ("GTA 5", "Dawnwalker"), and `exclude` lists names that contain it but are other games ("Minecraft Dungeons").

**A game always has a source (Terry, 22 Nov 2026: "Not having a source for patches is NOT acceptable. Ever.").** Every game in `registry.json` has at least one entry in `sources`, or a dated `sourceGap` with the reason and the next step, never neither; the registry test fails otherwise, so a game cannot be added without one. Two more source kinds exist besides `rss`, `html`, `steamNews` and `pressIndex`:

- `bluesky`: an official studio account, read through Bluesky's public API (`app.bsky.feed.getAuthorFeed`), the account's own posts only (no reposts or replies). Used for Ghost of Yotei (Sucker Punch) and Marvel's Wolverine (Insomniac), whose patch posts are not published anywhere else we may read. Only verified or studio-confirmed accounts; fan accounts that say they are unaffiliated (the Fortnite news and status accounts) are never used.
- `statuspage`: an Atlassian Statuspage history feed. Epic's public status page records every Fortnite update as "Downtime for vNN.NN Update"; the update is live when the entry says Completed, at that time.

A shared account or feed names its game with `mentions`, and `patchOnly` drops what is not a patch post. A source with `ps5Signal: always` that is official and says the update is live makes the PS5 row official without the post naming PS5. Update notes that list a PS5 build number ("PlayStation 5 (1.200.011)") count as a PS5 build that exists (Alan Wake 2); the title's PC number is not used as the update's name.

Current gaps, with the reason in `registry.json`: Gran Turismo 7 (gran-turismo.com is under PlayStation's website terms), Astro Bot (playstation.com support pages), Genshin Impact (no readable official feed found), and 17 older or live-service games with no per-game source registered yet (card feed-game-sources-rest). Press (Reported only) covers them meanwhile.

Press articles are read for facts only: the PS5 version, the download size, whether it is live, and when. Their text is never stored or shown. Requests to a site are spaced by its robots.txt `Crawl-delay`.

## Note platforms

Each note item is tagged with the platforms it is about (`NoteItem.platforms`), with the shared rules in `backend/src/ingest/platform-terms.json`. An item that names a PC-only thing (FrameGen, DLSS, AMD or NVIDIA GPUs, Steam Deck, Steam Controller, mouse and keyboard, ultrawide…) is tagged `pc` unless it also names a console. A heading about one platform ("PC", "Steam Deck", "PS5") tags its items. PS5 pages leave out items whose platforms don't include `ps5`. Headlines, summaries, key changes and push lines are shown on PS5 pages and in pushes, so they never carry a PC-only line; the fixture builder fails if one does.

## PS5 version

The PS5 version is the console's `XX.YYY.ZZZ` string. A studio's "Ver. 1.005.000" is the same build with the leading zero dropped, so it is stored as `01.005.000`. In a post that covers several platforms, only a version written next to "PS5" counts. A studio display name ("Update 1.1") or a PC build number is never stored as the PS5 version. A Steam post whose title is only the number its own "BUILD NUMBER:" or "BUILD:" line repeats (Two Point Museum "Update - 12.1.247768") is named just "Update", with the stored key unchanged; titles with no such line (Wukong "1.0.8.14860", Palworld "1.0.2.101103") keep the studio's name (bug-056). A Steam post that only previews, streams or announces an update ("what's coming", "... is coming!", REDstreams, system requirements) is news, never a release (bug-055). So are a developer diary with no version number ("Development Update #7"), a server maintenance or downtime notice (Gundam Battle Operation 2 "Application Data Update and Server Maintenance Notice"; a title that names a hotfix, patch or fix, or says "Maintenance-Free Patch", is still a release), and a patch for another game that shares the feed ("Patch 1.9.7 for the first Kingdom Come: Deliverance" in KCD2's feed) (bug-057, bug-058). A title that scopes the post to PC ("PC Hotfix", "DLSS 3 & Reflex PC Update", "PC-Only Update") makes no assumed PS5 row; backfill removes one the old rules made (bug-058).

## Backend jobs

1. `registry`: the per-game sources, edited by hand and stored in the repo for now.
2. `poll`: fetches each auto source at most hourly and creates `pending` releases with the extracted notes.
3. `confirm`: a review queue where a person approves a release, which moves it to `official` and triggers push.
4. `press`: matches press reports to existing releases and fills `version` and `sizeBytes` as `reported` when no official value exists.
5. Steam news keeps feeding the PC platform rows, using the existing `fetch-catalog.mjs` logic.

## 0.5.0 guards and alerts (roadmap 11)

- **72-hour guard.** An alert is raised only if its guard date is under 72 h old. A release that is already older is stored as pushed (`pushed_at` set) and sends nothing, for the push job and the app alike. This holds for press-only (`quiet`) reports and every other style.
- **Guard date.** `alert.from` in the feed: the moment a console-later update went live on PS5 (`alert_from`), else the PS5 row's `liveAt`.
- **Consoles later.** A Steam patch whose post says consoles get it later is `announced`; a week after the Steam post the backend takes it as `live` (liveAt stays Steam's date) and sets `alert_from` to that moment (the Steam date plus 7 days, not the time of the run that promotes it), so it earns its one standard alert, once, and a run that first reads the post weeks later (a newly onboarded game) opens no alert window. A rerun does not alert again (the row is no longer `announced`, and `pushed_at` claims the push).
- **Before PS5 launch.** A Steam patch dated before the game's PS5 release creates no PS5 row; it is not released on PS5.

## 0.5.0 upcoming games (roadmap 14)

- Source: IGDB PS5 `release_dates` rows (same date rules and overrides as the PS5 index). `scripts/upcoming.ts` writes `v1/upcoming/<igdbId % 10>.json` and `events.json` daily. Rules live in `src/upcoming.ts`.
- No invented dates: month, quarter and year dates keep their precision, tbd has no date. A game with no PS5 date row at all is not listed.
- A game stays listed 3 days after an exact release date so the release-day event reaches offline devices; older ones drop out, as do vague dates that have passed.

## 0.5.0 PS5 version, checked date, PC-only lines (roadmap 4, 9)

- **PS5 version.** `PlatformRelease.version` for PS5 is only ever read next to "PS5" in a post (or from a PS5-only post), never from a PC build number. A Steam post never fills it; a test covers a PC-only number.
- **Checked date.** Every `Field` carries `checkedAt`. When a fetch reads the same fact again (same value and verification), `checkedAt` moves to that fetch time, so the app can say "checked <date>".
- **PC-only lines.** `NoteItem.pcOnly` is true when a notes line is tagged for PC and no console (Steam Deck, mouse and keyboard, PC graphics, or a PC section). It is a grouping flag on the line inside the Steam notes. It is not a release status: there is still no "PC only" state for a release (Terry, 26 Oct). Lines stored before 0.5.0 are re-tagged on export; the app treats a missing `pcOnly` as false.

## 0.5.0 hot-set schedule (roadmap 11)

- Follows live on devices, so the server does not know which games are followed. The **hot set** is the games with a patch in the last 14 days plus `backend/src/sources/hot-pinned.json`, capped at 12 (`src/hot.ts`).
- Launch window (0.6.0, r060-dayone-patch-watch): a game whose exact PS5 day is from 2 days before to 7 days after today is in the hot set too, after the pinned list and ahead of recent patches, so its day-one patch is caught at the hot cadence. A derived (auto) game in its launch window is tracked for that week instead of waiting for the auto slice. A month, quarter, year or tbd date is not a launch; a game with nothing to poll is not either. The app-side alert is the release-day event in `upcoming/events.json` plus the normal N-3 push once the day-one patch is On PS5 (`dayOne` counts as major).
- bug-309 (2 Jan 2027): until now no derived game joined the launch window, because the index stores an exact day as `day` and the window looked only for an empty precision. Both count now. A busy window holds 30 to 75 games, so the hot set takes 12 (`HOT_LAUNCH_MAX`: registry and top-300 games first, then the nearest to their day) and the hourly full poll reads all of them. A derived game read only because it is launching keeps no news and matches no press headline, as in the auto slice.
- A second Actions schedule at :47 runs `npm run ingest -- --hot`: it polls only the hot games' sources (25 minute minimum interval, instead of 55) and skips the shared press sources. The hourly :17 run does everything as before and also uses the 25 minute interval for hot games. Hot games are therefore checked about every 30 minutes; the rest hourly.
- Budget: each hot run takes about 1 to 2 minutes (cached install, up to 12 games), so roughly 1,000 to 1,500 extra Actions minutes a month. The repository is public, so this is free. GitHub may delay scheduled runs, so these are targets, not guarantees.

## 0.7 faster checks for Library games (s-notes-faster-checks-library)

- The hot set now also holds every game any device follows (the relay's follow lists, loaded at the start of each run), most followed first, after the pinned list and ahead of launching and recent games. The cap is 52 (`HOT_MAX`; 40 until 2 Jan 2027): pinned and followed games take up to 40, launching games up to 12 after them, and the rest of the room goes to further followed games and then recent patches (bug-309).
- The relay Worker starts a hot run every 10 minutes (:02, :12, :32, :42, :52) and the full poll at :22 (docs/push-relay.md "Feed cron"). In a hot run a hot game's feed-type sources (Steam news, RSS, status pages) are due after 9 minutes (`FAST_POLL_MS`), so every hot run reads them; page sources (studio, publisher and Ubisoft pages) keep the 25-minute interval.
- Budget: about 2 to 3 minutes a hot run, 6 an hour (5 from the Worker plus GitHub's :47): roughly 9,000 extra Actions minutes a month, about 300 a day, free on a public repository. The Feed workflow's guard job writes the day's Feed minutes to the job summary and skips hot runs past the `FEED_DAILY_MINUTES` repository variable (900 if unset); full polls always run.
- Success measure: the median and p90 of notes lag (notes posted to notes in the feed) in `state/notes-lag.json`, before and after.

## 0.5.0 known issues (roadmap 16)

- `src/issues.ts` derives issues from stored notes at export time (no new table): a "Known issues" section or a "Known issue:" line, PC-only lines excluded. Id = hash of game and normalised text.
- A later release addresses an issue when one of its other note lines matches (one contains the other, or at least 70% of the shorter line's words are shared). Relisting it as known keeps it open. The match is a heuristic; a wrong match can be fixed by rewording, and nothing here alters the notes themselves.

## 0.5.0 similar games (roadmap 18)

- `similar[]` in the info shard comes from IGDB `similar_games` (`src/similar.ts`): `{ igdbId, name, coverId? }`, at most 8, unique, never the game itself. It is the weekly info refresh, so it costs no extra IGDB request.

## 0.5.0 news (roadmap 17)

- Allowlist: `backend/src/sources/news-sources.json`. Only the game's own Steam news feed. The PlayStation Blog is not on it (see the open check below). Press sites (Push Square, PlayStation LifeStyle) are facts-only for patches and never feed news.
- Stored: title, date, link (`news` table). Never body text. The source id stays in the database for audit and is not exported. The UI shows no source names or credits.
- Terms: Steam's `ISteamNews` is public and already used.
- Patch posts are not news; they become releases as before.

### Open check before App Store submission: PlayStation Blog terms

The PlayStation Blog's robots.txt allows `/feed/` (Crawl-delay 5), but playstation.com's website terms of use (read 2026-11-03, section on text and data mining) say users shall not use any "robot", "bot", "spider", "scraper" or other automated tool to access, obtain, copy, monitor or republish any portion of the site or its content. It is not clear that a public RSS feed is carved out, or that blog.playstation.com falls under those terms. Until Terry or Theo decides:

- The PlayStation Blog is not used for news headlines, and (below) not polled for patches either.
- It is no longer polled at all: `playstation-blog` in `src/sources/registry.json` is `fetch: manual` (Theo's call, 2026-11-03). Re-enable only with written permission from Sony. Nothing else depends on it: PS5 versions and live times come from studio posts, Steam posts and other allowed sources, and a release's `links.ps5Page` comes from the Steam post or from a studio page, or is added by hand. Data already stored from it stays; it is not refreshed.
- The same terms are why Sony's patch servers and PSN APIs are out (see the top of this file).

## Auto-onboarding (0.5.4, Theo)

The hand registry follows about 100 games; the PS5 index has 9,419. Every full poll derives a second, generated registry from the index and the published info shards (`v1/info`): each released game whose IGDB entry links a Steam store page gets one `steamNews` source (`auto-<appid>-steam`), the index's own cover, key art and PS5 date (no IGDB call), and `steamIsPcPort` when the publisher or developer is Sony or PlayStation. Hand entries always win: a game in `registry.json` (by IGDB id or Steam app id) is never auto-added, and an auto row never overwrites a hand row. Games not out yet, games with no Steam page (console exclusives, which stay link-only) and a second index entry for the same Steam app are skipped; the Feed log prints the counts and a fixed 20-game spot check every run (`scripts/auto-registry.ts`).

Tiers: hand-registered and device-followed games are polled every run as before, and any game with a patch in the last 14 days is in the hourly hot set. Everything else is polled in a rotating slice of `AUTO_SLICE` games per full poll (never-polled first, then the longest ago), cut short at `AUTO_BUDGET_MS` (9 min) so the job stays inside its 20 min limit. With 600 a run, about 5,300 games cycle in 9 runs. Unset or 0 (the default until the first spot check is signed) runs only the dry run. The same Steam rules apply (`assumed` on PS5 unless a port, predating the PS5 release, or the post says otherwise); nothing from an auto entry is ever `official`. An auto game is published (`index.json`, `games/<id>.json`) only once it has a release, so the feed branch stays small; its news headlines are not kept.

**Opt-in follow list (step 3).** A game outside the registry is polled hourly, not on the rotation, while a device that turned
on "Help keep my games up to date" follows it: the relay holds ids only (docs/api.md "Follow list without alerts"), the Feed
job reads the `hourly` flag, and the data rules above are unchanged (an auto game is still published only with a release).

## Link-only games and feed health (0.5.0)

Minecraft, Rocket League, Fortnite, Astro Bot, Gran Turismo 7, Ghost of Yotei, Wolverine, Alan Wake 2 and Genshin Impact have no readable official patch feed, so they stay link-only: registry `links` give the official site and patch-notes page. Six PS5 games with no history yet pin the official site only; their patch-notes link stays Steam news. See docs/api.md for the run checks.

## Note categories and pcOnly accuracy (0.5.0 item 4)

Checked against the latest patch posts of 22 games on Steam. A heading that names a kind of change (Fixes, Balance, New, Content) sets the category of its items. Under a generic heading ("Changes", "Patch Notes"), an item's own first word decides: Fixed/Resolved is `fixed`, Added/New/Improved/Implemented is `new`, Adjusted/Increased/Reduced/Reworked is `balance`, anything else stays `other`. `pcOnly` held up: PC-specific headings, graphics-driver versions, keybinds and Steam Controller lines tag PC; lines naming a console never do. Stray `[/*]` markup no longer becomes a note item.

## PS4 games that play on PS5 (Terry, 2026-11-06)

A PS4 game plays on PS5 through backward compatibility, so it belongs in the app and its PS4 patch history counts. Its release date line reads "Playable on PS5 since <PS4 launch>" (never "TBA" for a game that has shipped). A PS4 patch is stored on the release's PS5 row (reported, live) and the release carries an optional `ps4: true` in the feed. The app labels such a release "PS4 update"; apps that predate the field show it as an ordinary update. There is no `ps4` platform value (unknown platforms fail the whole decode).

Rule in the press matcher: a post about PS4 only counts for a game with no native PS5 release, or when the post predates that release. After a native PS5 version ships, PS4-only posts are ignored. `dropPreLaunchPs5` never removes a `ps4` release. A PC version number is still never shown as a PS5 version, and a PS4 version is not a PS5 version: the PS5 row's version stays empty for these.

## One patch, one release (0.5.0 duplicate audit)

Audit of the live feed (1,298 releases; the five games with most releases checked first, then every game): no repeated ids, and same-day pairs such as Hotfix 10.4.1 and Update 10.4.0 are distinct patches. One real duplicate: Control Resonant `1.4` (press only) and `1.4.0` (Steam), three hours apart. Cause: the version key was the literal text, so "1.4" and "1.4.0" differed. Now trailing zero parts are ignored when matching (`versionIdentity`: `1.4.0` = `1.4`, `2.0` stays `2.0`), but only within 3 days of the stored release, so Dead by Daylight "Patch 10.2" and "Patch 10.2.0", months apart, stay separate (also checked: 5 other pairs in the feed are months apart). A press report or studio post joins the stored release and adds its source and PS5 facts. `mergeSilentDuplicates` folds a press-only duplicate stored earlier into the real release on each ingest.

**Reused numbers (core-pc-only-13, 3 Dec 2026).** A studio or Steam post whose version number was last used more than a year earlier is a new patch, stored under a dated key (`2-2026-04-14`); its hotfixes within the year join it. Before this, Hades II's "Post-Launch Patch 2" (2026) merged into its Early Access "Patch 2" (2024) and never showed, and Enshrouded, Baldur's Gate 3, Hunt: Showdown and Ready or Not lost 60 releases the same way. Press reports already followed this rule (`PS5_RECYCLED_DAYS`).

## Data trust audit, 2026-11-04 (Priya)

Checked every live PS5 row in the feed (1,487 rows, 1,916 releases, not just a sample of 25) for internal consistency: date against the Steam post, verification against evidence, version never copied from PC. Pattern found: 87 Steam-assumed PS5 rows carried a "went live" date later than their Steam post (Indiana Jones Update 8 by 30 days, Apex by hours). Cause: a second post for the same release replaced the date of an equal-rank non-official field, while the release kept its earliest date. Fix: `liveAt` of an equal-rank non-official field keeps the earliest value (`mergeLiveAt`), and each ingest runs `repairAssumedLiveAt` to move stored rows back to the Steam post's date. Not checked from here: comparison against each studio's own PS5 page (no readable official feed for most games; Quinn's double-check should do that on the shortlist).

**Automatic PS Plus lineup (2026-11-04).** `src/plusAuto.ts` reads Push Square's "PS Plus Essential games for <month> announced" article (found on its `/tags/ps-plus` page, spaced by its Crawl-delay) and stores month, claim window and game names in the `plus_months` table; article text is never kept. The window ends the day before the next lineup ("rotated out ... on 1st December"). `plus.json` still works and overrides a month typed in by hand. Failure leaves what is stored; run with `--hot` skips it.

## PS Plus lineup sources, checked 2026-11-04 (Priya)

Goal: fill `plus.json` automatically (see docs/api.md, PS Plus monthly games). Manual entry stays as the fallback.

| Source | Result |
| --- | --- |
| PlayStation Blog / playstation.com | Website terms bar bots and scrapers. Not used. |
| Push Square | robots.txt allows articles and the public RSS feed (`/feeds/latest`, linked in its footer; Crawl-delay 5). Its terms page (`/terms`) has no bot, scraper or feed clause apart from competition entries. Feed items are teasers; the lineup is in the article page, which robots.txt allows. Candidate, same facts-only rules as the press pipeline: names and dates, text never stored. |
| PlayStation LifeStyle | robots.txt allows everything but `/tag`; its terms not yet read. Possible second source. |
| PSU.com | Cloudflare challenge returns 403 to automated clients. Not used. |
| Wikipedia | The API rate-limited this run (429) and its list pages are not a monthly feed. Not used. |
| IGDB | No PS Plus data. |

Next step: parse the monthly "PS Plus Essential games for <month>" article from Push Square when one is published, fill `plus.json` from it, and keep manual entry as the override. Not built yet: the month's article was not in the feed during this check, so there is no real sample to parse against.

### Push Square patch tag (2026-11-06)

Minecraft's `minecraft-bedrock-notes` (Mojang's launcher file, Bedrock is the PlayStation edition) is `ps5Signal: always`: its retail notes are about every Bedrock platform, so a post that says "PlayStation" and not "PS5" still makes the update. The body keeps its HTML, so headings and list items become note sections and items (a flattened body was one 60,000-character item, bug-074). The newest 5 entries are read in full and only those become updates.

Call of Duty's official patch notes are on callofduty.com/patchnotes: one living page per season and mode, with a dated block added for each update. The `codPatchNotes` kind finds a game's pages in the site's sitemap by `slugMatch`. It reads the two newest pages and makes one update per date. The date comes from a dated heading, else from a month-and-day element id or the contents line naming it. A season's undated opening notes take the page's earliest date. Black Ops 7, Black Ops 6, Modern Warfare III, Modern Warfare 4 and Warzone have these sources. They are `manual` (2026-11-30): the site answers browser identities only and refuses our reader's User-Agent, and we don't send a browser's identity to get round that. Modern Warfare II, Modern Warfare (2019), Black Ops II and Black Ops have no page in the sitemap, so they carry a `sourceGap`. These posts never say "live on PS5", so once a source is enabled their PS5 rows are `live` and `pending`.

Ubisoft's own site (www.ubisoft.com) is read with the `ubisoftNews` kind (allowed 3 Dec 2026). A game's page (`/en-us/games/<slug>`) or the shared `/en-us/news` page carries its news list as page data; on the shared page a source takes only the items whose Ubisoft tag is one of its `mentions` ("RAINBOW SIX SIEGE"). Items Ubisoft files as patch notes, or as a season, content or release update, are opened, at most four a run (twenty in a backfill); the article page carries the whole article as Markdown, and one with a "Patch Notes" heading is cut to start there. Everything else stays a news headline. Only these public pages are read, once a run per listing, with our own User-Agent; never Ubisoft's internal news API. Posts cover every platform, so the source is `ps5Signal: always`: a post that says it is out makes the PS5 row official, otherwise `live` and `pending`. A PS5 download size is taken only from a size written next to PS5, or from a post that names no other platform's size (`ps5SizeOf`, for every official source). Sources: Ghost Recon Wildlands (its game page; Last Rites, 6 Aug 2026, had notes only there), Rainbow Six Siege, The Division 2, Assassin's Creed Shadows and Origins, and Far Cry 5. The auto-onboarded Ubisoft games (Valhalla, Mirage, Black Flag Resynced, Anno 117, Prince of Persia: The Lost Crown) keep their Steam sources until they move to the hand registry under the same game id.

Publishers checked on 30 Nov 2026 for the coverage push, where no official page can be read:
- **Capcom:** residentevil.com, monsterhunter.com, streetfighter.com, capcom-games.com, game.capcom.com and capcom.co.jp send a CloudFront 403 to every client, browsers included. That happens from our cloud and from the GitHub runner alike, so none of them is a source. Capcom games keep their Steam sources. Steam has had no Resident Evil patch post since 2023, so those games stay stale on the coverage measure: we have no page of Capcom's own to show there has been no patch since.
- **EA:** ea.com answers our reader, but EA's user agreement reserves its content from text and data mining and bars access unless EA authorises it. So ea.com is not a source without EA's permission, which is Terry's call; this is the same as the PlayStation Blog. EA games read EA's own Steam posts. EA Sports FC 24 now has its Steam source. EA Sports UFC 6 has no PC version and no update page in EA's sitemap, so it carries a `sourceGap`.

`pushsquare-patches` reads Push Square's `/tags/Patches` list beside `/tags/updates`. The older list is where its PS4-era patch articles live (Assassin's Creed Odyssey 1.0.3 to 1.50, 2018 to 2019), tagged PS4. Same rules as the updates list: facts only, reported, one request per page at the site's Crawl-delay. PS4 posts in it count only for a game that plays on PS5 (no native PS5 release, or the post predates it) and are labelled `ps4`.

### Search aliases in the PS5 index (field `k`, #298)

Each index entry may carry `k`, a list of up to 5 aliases players type: IGDB alternative names plus franchise short forms ("GTA V", "GTA5", "COD: Modern Warfare II", "AC Odyssey", "FF7", "BG3"); built by `src/search-aliases.ts`. The app folds them like the name and only checks them when the name did not match; an alias equal to the query or starting with it ranks like a name prefix, so "ac" and "ff" surface the franchise, and a name hit always outranks an alias for the same game.

## Trust audit rules (r050)

Two store passes run every ingest, after the press posts are read:
- `dropPreLaunchPs5`: Steam-only PS5 rows dated before the game's PS5 release are dropped. A game with no PS5 date uses the PS5 launch day (12 Nov 2020), so Stardew Valley's and Monster Hunter: World's 2016 to 2020 Steam patches no longer read as PS5 updates.
- `labelPreLaunchPs4`: a press-reported PS5 row before the PS5 era, or before the game's PS5 release for a game that had a PS4 release by then, becomes a "PS4 update" with no PS5 version. A game with no PS5 date at all counts as a PS4 game.
The PS4 release days come from the bundled index (`b`); a bare checkout without the index relabels nothing.

A PS5 row is never dropped because it is dated long before the game's recorded PS5 release: that date can be a full-release or re-release date, not the first PS5 availability (early access, or a wrong IGDB date), so an early-row pass would drop real rows. A post within a week of the PS5 release is a day-one patch and is never relabelled.

## Early Access before a later 1.0 (r052-early-access-dates)

Only IGDB status "Early Access" counts, never Advanced Access (a few days of paid head start), Beta or Alpha. When a PS5 Early Access row comes before a later Full Release row, the game's PS5 date (`ps5Release`, `d` in the index) is the first playable day, so Steam patches from that period get PS5 rows. While the 1.0 is still ahead the feed and the index also carry `eaSince`/`fullRelease` (`ea`/`fr`). A game whose IGDB data mixes builds is set by hand in `scripts/ps5-date-overrides.json`. Games are refreshed from IGDB once when `IGDB_REV` (src/ingest/igdb.ts) is raised, and again while a 1.0 is still ahead. Diagnostic: the PS5 index workflow with `diagnose` lists every game whose earliest PS5 row precedes `d`; it writes nothing.

## What a post claims about PS5 (r050-feed-ps5-claim-fixes)

From Quinn's spot-check of 25 rows. The feed claims less when a post says less (`backend/src/ingest/claims.ts`):

- **A stated later time is the live time.** "At 02:00 UTC+0 on November 10 the updates ... will be available", "starting on November 12, 2026 at 06:00 (UTC+0)", "Tomorrow, October 27th ... @ 14:00 UTC": the PS5 row is `announced` with that time as `liveAt` and flips to `live` (and earns its one alert from then) when the time has passed (`promoteStated`). A date with no clock time is held to the end of that UTC day. It fires only when one sentence has a future marker (will, tomorrow, starting, arrives...) and this update's own words (update, patch, hotfix, version, season), and none of event, DLC, store, warbond, test, stream, before, by and the like; a sentence naming PS5, PlayStation or consoles wins over the others; maintenance counts only in a post titled as an update, plus its stated duration. A sentence that puts the release on the post's own day, or is about "the next patch/update", never holds a row. A date with no clock time holds to 23:59 UTC that day, so a morning release can show live up to 11 hours late. A sentence about a hotfix in a post that is not itself a hotfix, or one that names a version other than the post's own, is another release's time and holds nothing (DbD 9.1.1 said a hotfix follows tomorrow; r050-hold-narrowing). Both skips are off for a sentence that names PS5, PlayStation or consoles, because a console build number ("PS5 version 1.05.000" under "Update 1.5") or a console hotfix line is this release's own. Cases that change: only a hotfix sentence or a named other version that does not mention the console. Known limit: a sentence that names no version and no hotfix but is about another release is still held. Dates in the past, over 14 days out, or the post's own day (date only) are ignored. It fails toward live: a live patch held back costs more than an alert 90 minutes early (Quinn's scan of 2,664 real posts fired it on 96, down from 296; 90 after r050-hold-narrowing). An official post keeps its `official` verification while it waits.
- **Test builds are not releases.** A title with PTB, public test, test build, beta, preview or playtest makes no PS5 row (a multi-platform test post is dropped; a Steam one keeps its PC row only).
- **No PS5 assumption from PC-scoped posts.** Two or more other platforms' builds with no PlayStation named ("Windows: v1.0.6.2132 / Mac: v1.0.6.776"), or "added on PC, rolling out soon to other platforms", gives no assumed PS5 row.
- **A title that names a PC-only modding tool makes no assumed PS5 row (bug-142, 15 Dec 2026).** "Game and Creator Kit Patch Notes" (Hogwarts Legacy), a modding update, kit or tools, an SDK, a map, level or alpha editor, or a Workshop hotfix is about the PC build (`pcToolTitle`, part of `pcTitledPost`). A Creator Kit title is PC whatever else it lists; the other tools keep their row when the title joins them to other work ("… and Game Update"), or names PlayStation or consoles. Each ingest drops the assumed rows such a name already has (`dropPcTitledAssumedPs5`); official, reported and pending rows stay. On the 15 Dec state: 19 rows in 16 games, top-300 coverage unchanged (222 of 276).
- **"Patch N - Hotfix M" is its own release (data-hades-balatro, 15 Dec 2026).** A title with a numbered patch or update followed by its own numbered hotfix ("Post-Launch Patch 2 - Hotfix 5", "Update 8 \u2013 Hotfix 1") is named "Patch 2 Hotfix 5" with version key `2-hotfix-5`. Named by its first number it shared Patch 2's key and joined it, so Hades II's newest update read 14 Apr 2026 while Steam had hotfixes on 3 Jun, 10 Jun and 28 Jul. A read of the hand games' Steam feeds (99 sources) found the shape in two: Hades II (5 hotfixes) and Indiana Jones and the Great Circle (1). A backfill of those games brings the hotfixes in (check on a state copy: Hades II +5 releases, the newest 28 Jul 2026 with notes).
- **An assumed row turns official when the update's own notes name PS5 as covered (bug-141, 15 Dec 2026).** A line such as "Fixed a crash on PS5" or "[PS5] Fixed …" (`ps5CoveredLine`: never a platform list, a delay word, a known issue, or a controller a PC player plugs in, unless it says "on PS5") makes the live PS5 row `official` on every ingest (`promoteAssumedNamedOnPs5`), for rows made before the rule or whose notes arrived later. Status, date and alerts do not change; PS4 updates are skipped. On the 15 Dec state: 430 of 19,500 assumed live rows (official live rows 479 to 909).
- **No PS5 assumption for a game with no PS5 date (bug-107, 7 Dec 2026).** A game the bundled index gives neither a PS5 date (`d`) nor a PS4 date (`b`) (IGDB lists PS5 for it as TBD, or no day at all: Euro Truck Simulator 2, Supermarket Simulator, Pao Pao) is not out on PS5, so a Steam post makes no assumed PS5 row for it, and each ingest drops the assumed rows it already has. A game with any official, pending or reported PS5 row keeps its assumed rows (Dead Age 2, Popcorn Rocket and Synth Beasts: the studio says PS5, IGDB lacks the date). The rule that made every Steam patch an assumed PS5 row dates from 27 Oct 2026 ("Steam news is the source of truth"); it did not ask whether the game is on PS5 at all.
- **A date known only to a month, quarter or year is not a launch day (bug-308, 1 Jan 2027).** The index stores "2026" as 2026-12-31 with its precision (`q`), and the feed keeps that precision (`ps5ReleasePrecision`). When that day passes, the game is still not taken as out: a PC post gives no assumed PS5 row until a source other than our own assumption has a live PS5 row for the game, and no patch is called day-one from such a date (`src/ps5Day.ts`). Assumed rows such a game already had are dropped on every run (Beyond Contact, "2022", had four), and the feed check fails if one is published. A date the index withdraws (TBD) is removed from the stored game.
- **A PC post's size is never a PS5 size (7 Dec 2026).** From a PC source (Steam news, a PC-only registry entry) a PS5 row takes a download size only when it is written next to PS5 ("PlayStation 5: 2.5 GB"); the post's only size (Ready or Not 1.5.3's "6GB" from the Steam FAQ) is the PC download. A backfill repairs a size this same source stored on the PS5 row that is not the post's PS5 size: it replaces it with the post's PS5 size, or clears it when the post names none (`repairOwnPs5Size`). It only touches a stored size that the post itself carries, so another post's or source's size stays. On 7 Dec this found 55 of 96 kept Steam-sourced sizes that were another platform's (AC Shadows 1.1.12 showed Xbox's 20.42 GB, the post says PlayStation 5: 2.3 GB).
- **Official because the studio's own notes name PS5 as covered (7 Dec 2026).** A Steam or studio post that would make an `assumed` PS5 row is `official` instead when one note line says the change covers PS5 ("PS5: Fixed a crash on the map", "Fixed audio drops on PC, PlayStation 5 and Xbox Series X|S") and the post has no sign of a later PS5 build. The row is `live`, dated the post's own day, nothing back-dated, with no PS5 version or size copied from PC. It does not count when: the line is only a platform list or cross-play ("Cross-play between PC, PS5 and Xbox"); the line is a known issue still being worked on ("We are aware of an issue on PS5"); it is a PS5 controller, DualSense or button-prompt line; any console line carries a delay word (soon, later, coming, will follow, will be available, at a later date, rolling out, upcoming, shortly, console version, PC only); or a line gives "PC and Xbox" with no PS5 on it. A post that states a time for PS5, or an earlier post of the release that held the row until a time, stays as it is. Code: `ps5CoveredLine` in `backend/src/ingest/classify.ts`. On the 7 Dec feed it moved 15 of 159 assumed registry rows from the last 90 days to official; the other 144 stay assumed (and Companion tips built from them stay held back).
- **Coverage method change (7 Dec 2026).** From 7 Dec, games with no release date are not measured by `ps5-coverage.ts`: a top-300 game whose PS5 date is TBD, with no day and no PS4 date, is left out of the denominator. The same 7 Dec feed reads 218 of 280 on the old method (177 covered + 41 allowed) and 215 of 275 on the new (174 + 41). The covered count falls by 3 because Euro Truck Simulator 2, Supermarket Simulator and Pao Pao had been counted through assumed PS5 rows that bug-107 removes. The release gate's "coverage must not fall since the last beta" compares like for like: a beta measured on the old method is compared with an old-method number (218 of 280 / 177 covered on 7 Dec), a later one with the new.
- **Coverage set pinned (15 Dec 2026).** `ps5-coverage.ts` measures the ids in `backend/scripts/ps5-coverage-top300.json`, the first 300 of the bundled index as it stood before the 15 Dec rebuild (#975), not the first 300 of whatever index is bundled. Before this, any rebuild re-ranked the index by popularity and moved the number on its own: the same feed read 223 of 276 on the old index and 173 of 251 on the rebuilt one, with no change to a single patch. With the set pinned, the rebuilt index reads 221 of 275 (172 covered + 49 allowed); the 2-game difference from 223 of 276 is IGDB data (Supermarket Simulator now dated, Nomad Drive now TBD, Construction Simulator: Evolution moved to 2027) and The Witcher 3: Wild Hunt Remastered, which the rebuild lost and #981 restores. Change the set only on purpose, with a before and after count.
- **Announcement headlines are news.** "Palworld's next major update, Feybreak, releases on Dec. 23", "Title Update coming this week!", "Season Echo Coming Soon": a title naming the next/upcoming update, or one coming/releasing soon, tomorrow or on a date, makes no release and no PS5 row; the notes post that follows is the release. (Quinn's scan of 2,664 posts: 7 titles, all announcements.) Releases already stored from such a post are not removed by the backfill.
- **The studio's whole version string is kept** ("10.2.2a", not "10.2.2").
- **Repair.** A backfill (`--backfill <since>`) re-reads official posts and corrects only the PS5 row that post itself made under the old rules (same source, `liveAt` equal to the post time); rows from other sources and confirmed rows are left alone. The backfill also reads every derived (auto-onboarded) game that has a PS5 row, one Steam request each, 250 ms apart, because the hourly slice never re-reads a post it has seen (about 2,200 games, roughly 15 minutes), and it never adds news headlines for them. Steam's feed returns its last 100 posts per source, so older rows are not reached. A release already stored under a wrong name (for example `dead-by-daylight@10.2`) keeps its id and name; remove it by hand if it matters.

## State size (feed branch)

The feed branch carries the state database gzipped (`state/playscribe.db.gz`). GitHub rejects a file over 100 MB. Publish prints the compressed size on every run, adds a warning annotation at 80 MB and, at 90 MB, publishes and then fails the job so the feed stays current but the failure is loud. Measured 12 Nov 2026: 186 MB raw, 38.7 MB compressed; `releases` is 145 MB of it (notes 116 MB). Release notes are not pruned: they are the product and are only removable if they can be restored exactly from the published game files.

Backfill also removes the release an announcement headline made under the old rules (only when that post is its sole source and day), and no pass moves a stated PS5 time back to the Steam post: the old `repairAssumedLiveAt` pass is retired because it undid every stated time after its first run (found by Quinn on DDV Season of Scares, 12 Nov).

### Alert age

The 72 h alert guard counts from `alert_from` (the moment a console-later update went live on PS5), else from the live date. `alert_from` is ignored when the update's own live date is more than 30 days old, so promoting a years-old announced row never opens a fresh alert window, in the push job or in the feed's `alert.from` (`alertFromOf`). Found 12 Nov 2026: 11 rows with 2023 to 2026 live dates were promoted at 17:05Z with alert_from = now and were claimed by the push job in the same second; no follower devices matched, so nothing was sent. Root cause (feed-stale-announced-rows): the rows were not stale; run 43257955413 polled 600 newly onboarded games for the first time, their old console-later posts made announced rows, and `promoteAnnounced` in the same run used the run time as `alert_from`. It now uses the Steam date plus 7 days, which also covers updates under 30 days old (`backend/test/staleAnnounced.test.ts`).

Two posts of one source on one day share a release. A later plain post (a hotfix note minutes after) no longer releases a PS5 row an earlier post held until a stated time, and the backfill repair treats an assumed row written by a later same-day post as the earlier post's own (r050-duplicate-post-repair, DDV Season of Scares).

## PS5 coverage measure and the Sony studio help centers (30 Nov 2026)

`backend/scripts/ps5-coverage.ts` measures the product's one job: of the 300 most popular released games in the app's index, the share whose newest PS5 update is within 365 days and lists notes. The Feed run logs it and annotates every breach (it never fails the run). A game with the publisher's own evidence that no patch is expected goes in `backend/scripts/ps5-coverage-allow.json` with that reason and the date it was checked; nothing is allowed by guess. An entry checked more than 90 days ago counts as "allow expired", not covered, until the publisher's page is read again.

**Sony studio help centers are not read (9 Dec 2026).** Santa Monica Studio, Naughty Dog, Insomniac and Bend Studio publish PS5 patch notes in Zendesk help centers with a public JSON API, and Terry said yes to reading them if their terms allow it. We could not read any of their terms: all four help-center home pages (support.sms.playstation.com, feedback.naughtydog.com, support.insomniac.games, support.bendstudio.com) refused an automated fetch with a client error, so there is no footer link or clause to quote. The terms we do have, PlayStation's website terms (read 2026-11-30, section 10, "No text mining, data mining or AI training"), bar "robot, bot, spider, scraper" tools and any "text or data mining or web scraping in relation to our site". Until someone reads each help center's own terms in a browser and they allow automated reading, all four are barred and no source points at them. The `zendeskHelp` reader (`parseZendeskArticles`, `publishedIsLive`) stays in the code, switched off, with its parsing tests. Still without PS5 notes from the studio: God of War Ragnarök, The Last of Us Part I and II Remastered, Marvel's Spider-Man 2, Wolverine, Days Gone, Astro Bot, Marvel's Spider-Man Remastered, God of War (2018), Death Stranding 2.

**Valorant (6 Dec 2026).** Riot's game-updates page is readable (robots allow it). Its listing carries a one-line blurb, so the feed opens each patch-notes page (the newest four a poll, those since the date in a backfill) and reads the notes from it. The notes never name PS5 (one set of notes for PC and console), so the source is `ps5Signal: always`, dated from the console launch (`notBefore`), and `alwaysPending: true`: the pipeline never makes a Valorant PS5 row official or live on its own, whatever the text says ("now available", a stated time); every row waits for a person.

**No Man's Sky (6 Dec 2026).** nomanssky.com/release-log is readable (robots allow all). Each patch card lists the platforms the patch is out on as badges, and Hello Games adds PS5 when that build ships. The feed reads the newest four cards a poll (those since the date in a backfill), opens each patch page for its date and notes, and adds an "Availability" line naming the badged platforms. A patch badged PS5 states it is available on PS5, so its PS5 row is official; a PC-only patch names only PC and makes no PS5 row.

**Terms log for every new source (Terry, 6 Dec 2026).** Before a source reaches a PR, write a terms log in the shared feed folder (`feed/<site>-terms-<date>.txt`): robots.txt in full, the site's terms clauses quoted (or "none published" with the URLs tried), the date read, and the reading of it. The PR links the log. If a clause bars automated reading, the source is not added and the coordinator is told; a site with no readable terms goes to Terry with "read them" as the default (PUBG and No Man's Sky, 6 Dec 2026, both yes).

**Same console build, one release (6 Dec 2026).** A date-named press row ("PS5 update") that reports a PS5 build number folds into an earlier release of the same game that carries the same build, up to 21 days before it. The registry's `ps5Builds` gives the studio's release its build (Cyberpunk 2077: 2.5 is 02.500.200), so the notes page is the one players see, not a noteless duplicate on top.

**Updates confirmed in the registry, `ps5Confirmed` (2 Jan 2027, bug-342).** Elden Ring and Nightreign post their notes to Steam without naming PS5, so every update read "Likely on PS5", and updates that never reached Steam (1.17.2) were missing. The publisher's own notes list PlayStation 5 for each. Its robots.txt allows the pages, but its website terms limit use to personal and non-commercial, so the feed doesn't read them: the pages were read once, on 2 Jan 2027, and only the version, the day, that it names PS5 and the page's address were entered in `registry.json`. Read no more of them until Terry has answered on the terms (bug-343). The same pause covers the three games the feed read there (The Blood of Dawnwalker, Tekken 8, Dragon Ball: Sparking! Zero): their `bandaiNews` sources are `fetch: manual` since 2 Jan 2027, and what was stored stays. To resume, set them back to `auto`. The PS5 row turns official and links the page. An update with no Steam notes stays without notes and links the page; the app reads the `ps5-confirmed` source and says "Playscribe doesn’t have the patch notes for this update." (bug-344). A new Steam post for these games still reads "Likely on PS5" until someone confirms it.

**PUBG: BATTLEGROUNDS (6 Dec 2026).** pubg.com/en/news (robots allow all) posts each update's patch notes, labelled PC and CONSOLE. The Steam posts made a PS5 release per patch with no notes. The `pubgNews` source reads the list (script state in the page) and opens the newest patch-notes posts; a page's notes join the release of the same version. The page says CONSOLE, never PS5, so the source is `alwaysPending`: a person confirms the PS5 row. The page also gives the console maintenance date, which can be later than PC's (44.2: PC 2 Dec, console 10 Dec); reading that date is a follow-up.
- **Notes we know we can't read (bug-169).** A game whose PS5 versions are known (status page, Steam post, press) but whose notes sit only where an allowed reader can't go is written down in the registry as `notesGap` (reason, next step, date, like `sourceGap`). While its newest live PS5 update has no notes, the index entry carries `notesReadable: false` and the app says so honestly instead of promising notes will come. It needs a logged check of the terms or the block; a game with no source at all stays `patchSource: false`.
- **Link the notes (s-notes-barred-games-link-the-notes).** Registry `notesLink` is a public https address of the studio's own notes or news page. It is only ever linked, never read by machine (a barred site is not opened to find it). The index entry carries `notesLink` while the newest live PS5 update has no notes. `ps5-coverage.ts` prints three groups: notes in app, linked only, nothing. A linked game is never covered.
