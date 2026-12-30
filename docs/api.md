# Playscribe API v1

Everything is free for now. There are two ways to read the same data:

1. **Static feed (what the app uses).** An hourly GitHub Actions job (`.github/workflows/feed.yml`) polls the sources and publishes JSON to the `feed` branch:
   - Base URL: `https://raw.githubusercontent.com/tezbo/playscribe/feed/v1/`
   - Responses can be up to about 5 minutes stale (GitHub's cache).
2. **Local server (development on the Mac).** `cd backend && npm ci && ADMIN_TOKEN=dev npm start` serves the dynamic API below on `http://localhost:8080`. The simulator can reach it.

Every type below is defined in [ps5-patch-data.md](ps5-patch-data.md). The server adds `revision` and `updatedAt` to `Release`. `NoteItem.spoiler` (true or absent) is set by the feed from 7 Dec 2026; `headline` and `keyChanges` never quote a spoiler line, a sub-heading or a lead-in. Alert copy (Terry's pick, 8 Dec 2026): title "New PS5 update"; body "{Game} has a new PS5 update.", or "No patch notes found yet for {Game} {update name}." (reordered 9 Dec so a Closed banner cut to two lines still says there are no notes) when it has no notes. `Release.headline` and `Release.keyChanges` are sent since 27 Nov 2026 (`src/digest.ts` `headlinesOf`): the headline is the post title's subtitle when it has one ("Update 7.2: The Decimation") and nothing else, cut at a word with an ellipsis only when cut and never inside a bracket (since bug-215, 24 Dec 2026: a line from the middle of a list is not the post's summary, so a post with no subtitle gets a count of its own changes instead, `headline` is absent only when the update lists no changes; wording Ezra's, signed by Iris: kinds in the order new things, balance changes, fixes, other changes, each only above 0, commas with "and" before the last ("3 new things, 2 balance changes and 9 fixes", "14 fixes"), "other changes" alone reads "6 changes", digits always, PC-only lines not counted; live state 24 Dec: 8 subtitles, 51,986 count lines, 325 none of 52,741 releases); key changes are up to 3 quoted official lines, never the same line twice (since bug-215 they start at the post's best line, which the headline no longer quotes). A list mark the post wrote in front of a line (a dot, bullet, dash, star, plus or arrow followed by a space) is stripped from every note line and from the lines quoted here (bug-215: Hades II's doubled bullets); "-10% damage" and "+10 health" keep their sign. Neither quotes a launch banner (an uncategorised line, with no change verb or when/if clause, that only says something is out, live or here, so "Window mode is now available" under New and "Fix crash on startup when no audio devices are available" stay: "Blue Prince is Out Now", "Our latest Hotfix 1.1.2 is now live!", "… is available on Steam, PS4, PS5"), since bug-144; a line over 220 characters leads by its first full sentence, and only when no shorter line fits. Both are absent when no line fits, and the app then shows no subtitle, never a filler. Releases the app bundles with a hand-written headline get none from the feed. Note groups written for creators and modders (API, scripting, add-ons, components, editors, and the other titles listed in `src/sources/creator-groups.json`) are folded into one last group, "For creators and modders", with each item led by its old group name ("API: …"); `Release.foldedGroups` lists the old names, so nothing moves unlogged. Those items never lead a headline. Same-titled groups are merged into the first wherever they sit (`Release.mergedGroups` lists them; since bug-098 the repeat no longer has to be back to back). The same line twice in a row in one group (3 words or more, spacing and a closing full stop aside) is sent once, also where a merge puts it back to back; a repeat further down or in another group stays, because it carries its heading's meaning. Group names that are code identifiers (`WidgetComponentGizmo`, `minecraft:swing_sounds`, `.mcstructure Files`) fold into the creators group for every game, and `perGame` in `creator-groups.json` lists the technical names that fold for one game only (Minecraft's Commands, Logging, Editor, Debugger). Summary-plus-link (`src/summaries.ts`, held until the legal check clears): a release with no notes of its own can carry `notesKind: "summary"`, `notesSummary: { text, writtenAt }` (2 or 3 sentences, 280 characters at most, our words) and `fullNotesUrl` (https, a host in the app's brand map). All three are absent everywhere else, and `notesSummary` is not the app's own `summary` string. The sources it was written from stay internal. The coverage report counts such a release as "summary only", never as covered. `summaries.json` ships empty until the legal check clears, so no release carries these fields yet. The other app-only fields (`summary`, `video`, `videoNote`) and `NoteItem.spoiler` are not sent yet, so decode them as optional.

`Game` is `{ id, igdbId, name, cover: { imageId, url } | null, artwork: { imageId, url } | null, squareCover: { imageId, url } | null, ps5Release, ps5ReleasePrecision?, ps5TitleIds }`. For the square game tile, use `squareCover` when present: the studio's own square cover from IGDB (`t_720p`), shown as it is. It is rare. Otherwise `artwork` is the studio's official landscape key art from IGDB (textless key art first, then key art with a logo, then plain artwork; never concept art, logos, icons or alternative covers), 1920×1080 `t_1080p`, for the app to centre-crop. When both are null the app fits the portrait cover over a blurred fill. The bundled PS5 index carries them as `s` and `a` (IGDB image ids; build `https://images.igdb.com/igdb/image/upload/t_720p/<s>.jpg` and `…/t_1080p/<a>.jpg`, or `t_720p` for smaller tiles). There is no store tile art: Sony store data is out of bounds. `ps5ReleasePrecision` is `month`, `quarter`, `year` or `tbd` when IGDB has only that (a year-only date is stored as 31 Dec), and is absent for an exact day. The bundled PS5 index carries the same thing as `q` on each game. **Early Access before a later 1.0:** when IGDB lists a PS5 row with status Early Access ahead of a later Full Release row (Advanced Access, Beta and Alpha do not count), `ps5Release` is the first playable day, not the 1.0 day. While the 1.0 is still ahead `Game` also carries `eaSince` (the first playable day, same as `ps5Release`) and `fullRelease` (the 1.0 day) with `fullReleasePrecision` (`month`, `quarter` or `year`, absent for an exact day; a year-only 1.0 is stored as 31 Dec, so show "Full release 2026"); both are absent once the 1.0 day arrives or when there is no such pair. The app shows them on separate lines, "Early access since 22 Jan 2024" and "Full release 3 Mar 2027", never "TBA", and the game sits in Playing, not Upcoming, because its PS5 row is live. The bundled index carries the same pair as `ea`, `fr` and `frq` (the precision of `fr`, same values) on each game, with `d` the first playable day; the index is static, so the app treats `ea`/`fr` as live only while `fr` is after today. Dates are UTC days. Hand-set dates in `scripts/ps5-date-overrides.json` win (Minecraft and MultiVersus are set there because their IGDB Early Access rows are a console announcement and a 2022 beta of a rebuilt game).

**Front cover focal point (0.7, optional, #467):** a game may carry `coverFocus: { x, y, scale? }`, the point of its landscape key art that the Closed-pose front cover keeps in view: `x` and `y` from 0 (left, top) to 1, and `scale`, an optional zoom of 1 or more beyond filling the cover (absent = 1). The cover is about 466 × 678 pt, so a wide image loses most of its width; absent means the centre. The app places the point at the cover's horizontal centre (and, at large text sizes, in its top half), clamped so the art always covers the cover. The bundled catalogue carries it on the game record under the same name. Set it only for art whose subject or logo sits off centre.

**Front cover trailer loop (0.6.0, optional, s-06-cover-trailer-loop):** a game may carry `coverLoop`, the https URL of the publisher's own official trailer mp4. In Trailer loop cover mode the app plays it muted and looping on the Closed front cover, straight from that URL through the system player: it is never downloaded, re-hosted, trimmed, re-encoded or cached beyond the player's buffer. Absent, not https, under Low Power Mode, with Reduce Motion on or with Autoplay videos off, the cover shows Key-art motion. Only an official source qualifies; a fan upload or a re-encode does not.

A release is **On PS5** only when its `ps5` platform row has `status == "live"` and `verification == "official"`. This rule comes from the app rules in ps5-patch-data.md.

## Static feed

| File | Contents |
|---|---|
| `index.json` | `{ version: 1, updatedAt, games: [Game & { latestReleaseId, releaseCount, updatedAt, patchSource? }] }`. Fetch this first. If `updatedAt` hasn't changed, nothing has. `patchSource: false` marks a registry game with no patch source the feed can read: no source at all (its `sourceGap`), or, with nothing served yet, only `fetch: manual` sources for its PS5 patches (the Call of Duty patch pages refuse our reader, bug-101). It is listed for its basics, but nothing fetches its patches, so the app says it can’t get PS5 updates for the game (bug-150), never "No updates yet". Games with a source leave the key out. `notesReadable: false` (bug-169) marks a game whose PS5 versions the feed knows but whose notes no allowed source carries (the registry's `notesGap`: Fortnite, the Sony first-party games, Grand Theft Auto V) while its newest live PS5 update has no notes. The app says Playscribe can’t read this game’s patch notes, never “No patch notes found yet… we keep looking”. The key leaves by itself the day the newest update has notes; games with a readable notes source never carry it. `notesLink` (an https address, s-notes-barred-games-link-the-notes) is the game's own studio notes or news page, from the registry's `notesLink`, present while its newest live PS5 update has no notes (or it has none yet). The app shows it as the page row "Official news page" with the caption "Opens the game’s own site. It may not list this update."; it is a general page, so it never counts as covered and never earns the alert words "Patch notes linked.". `ps5Unreadable: true` (bug-221) marks a Sony first-party PC port (God of War, God of War Ragnarök, The Last of Us Part I, Marvel's Spider-Man Remastered, Days Gone) whose PS5 patches only Sony publishes, on sites whose terms bar automated reading, while the game has no live PS5 row: PC rows may be served, but its PS5 updates cannot be read, so the app says Playscribe can’t get PS5 updates for it, never "No PS5 updates found yet". Absent otherwise and gone on the day a live PS5 row exists; the list is `src/sources/ps5-unreadable.json`. `lastSuccessfulCheck` is present only while the latest read of one of the game's own sources failed (see "Couldn't check" below). |
| `games/<id>.json` | `{ game: Game, releases: Release[], issues: KnownIssue[], tips?: [{ release, text }] }`, releases newest announcement first. `KnownIssue` is `{ id, text, status: open\|addressed, firstReleaseId, addressedBy?, addressedAt? }`: lines from a "Known issues" section (or a "Known issue:" line) in a release's notes, PC-only lines left out. `id` is a stable hash of the game and the text, so the app can follow it across releases. When a later release lists the same thing among its fixes, `status` becomes `addressed` and `addressedBy`/`addressedAt` name that release: the event for a followed issue (the app alerts once, with the same 72 h guard, using `addressedAt`). A later release that lists it as known again keeps it open. `contentLaunches` (mf-01) is present only for a game with at least one: `[{ id, name, kind: expansion\|dlc\|free-update, date }]`, newest first, at most 5, none older than two years; `id` is `<gameId>@<YYYY-MM-DD>`, `date` the UTC day of the post. Each is read from an official headline that says it is out ("… Expansion Out Now", "<Game> - <Name>, Available Now!"); announcements, pre-orders, sales, patches and press headlines never count. A launch no official post of ours says is out is not in it, so the app claims nothing else; `kind` is `dlc` when the headline does not say expansion or free. `tips` (s-07-tips-app-wire) is present only for a game with Companion tips that may show: each is one plain line written from one official note line of `release`, published only while that release is in `releases` with a live PS5 row that is official or reported (docs/companion-tips.md). The app checks the row again before showing a tip. |
| `checked.json` | `{ version: 1, checkedAt }`: when the Feed last really read its sources (bug: Jun, 26 Dec 2026, the Checked line read 8 hours on a quiet night). `checkedAt` moves each run that polled at least one source and had no more than half of them fail; a run that read nothing or mostly failed leaves it. `index.json`'s `updatedAt` stays the newest data change, and the app still decides whether to re-read by it, so a quiet run changes no big file. The app shows `checkedAt` in "Checked for PS5 updates" and falls back to `updatedAt` when this file is absent or older. A few bytes, so it can be fetched on every foreground. |
| `latest.json` | `{ updatedAt, releases: Release[] }`. The 100 most recently changed releases, for a background refresh check. |
| `news/<id>.json` | `{ items: [{ gameId, title, date, url, verification }], newestAt? }`, newest first (`date` always present; `newestAt` is the date of the newest story in `items`, absent when `items` is empty, for the quiet-news line; `series?: { name, items: [{ gameId, gameName, title, date, url, verification }] }` is the stories of the last 60 days about OTHER games of the game's narrowest IGDB collection or franchise that has any (never an umbrella brand such as Marvel, Disney, Star Wars, matched by exact name; never the game's own stories; deals left out; newest first, at most 20), absent when none; each row names the game it is about in `gameName`; the join is by IGDB series id from the info shards' `series: [{ id: "c<collection>"|"f<franchise>", name }]`, refreshed weekly), at most 20, for one tracked game, and for a top-300 game that was onboarded automatically (its own Steam news only). Headlines only: title, date and a link that opens in the browser. Never article text, and never a source name or credit (the UI shows none). Official non-patch posts from the game's own Steam news (`verification: official`), plus headlines that name a tracked game from the public RSS of Push Square (Terry's yes 2026-11-05), PC Gamer, IGN, Polygon, GameSpot and GamesRadar+ (Terry, 2026-11-09), all `verification: reported`; no other press site and not the PlayStation Blog. Sale and merch headlines ("20% off", keycaps, figures, store openings) are not news and are left out; the pipeline logs each hidden title (r054-news-promo-merch-filter). Show Reported items with the Reported tag; the title, date and link are all we keep. |
| `info/<n>.json` | `{ games: { [igdbId]: { summary?, storyline?, genres?, firstRelease?, videos?: [{ youtubeId, name }], links?: { official?, patchNotes?, trophies?, maps? }, similar?: [{ igdbId, name, coverId? }] } } }`, where `n` is `igdbId % 100`. The basics for every game in the bundled PS5 catalogue, tracked or not, and for every registry or index game that IGDB does not list on PS5 (looked up by id), so no game page is ever blank: description, genres, first release, and YouTube videos with the launch trailer first. `stills` (s-11a, for the World reel) is `[{ imageId, kind }]` with `kind` `screenshot` or `artwork`: IGDB image ids, landscape only, screenshots first (at most 8) then key art that is not a logo, icon, cover or concept sheet (at most 4), absent where IGDB has none; the app builds the picture from the id as it does for covers (`https://images.igdb.com/igdb/image/upload/t_1080p/<imageId>.jpg`). `links.official` is the game's official website; `links.patchNotes` is the page its patch notes are posted on (the studio's PS5 news page where we have one, else its Steam news, never for a separate PC port). Both open in the default browser. `links.trophies` and `links.maps` are optional and come only from `sources/registry.json`: a trophy-list page and a map page a person has opened and confirmed for that game (https only, never derived from the title). They feed Companion's Trophies and Maps link rows; when absent, the app shows neither row. `similar` is IGDB's similar games for the "Similar games" row: at most 8, never the game itself; `coverId` is an IGDB image id (`t_720p`). `modes`, `themes` and `franchises` are IGDB's own names, as stored (franchises joins IGDB franchise and collection names, de-duplicated); `timeToBeat` is hours to the nearest tenth from IGDB's time-to-beat, each key only where IGDB has it. All four are absent where IGDB has nothing, never filled from anywhere else. `summary` is also the game's premise for Companion (label "Game database"); `storyline` is never shown, since it can tell plot. `world` (s-world-lite-01-feed) is optional, for a few games only (five in 0.8): `[{ id, section, title, body, verification, spoiler }]` in the order written, each one short setting or opening-premise line (`body` at most 300 characters; `id` is `w-<game>-<slug>`; `section` is Lore, Locations, Characters or Factions; `spoiler` is always false). `verification` is `official` (label "Official game material") or `database` (label "Game database", a paraphrase of the IGDB summary). Absent, never an empty list, where we have none. The sources (link and exact quote) of each entry stay in `src/sources/world/` in the repo and are never exported (V-3); `npm run world-check` holds each entry to its source. Refreshed weekly. With no patch history, a game page leads with its release (date from the PS5 index) and these. |
| `upcoming/<n>.json` | `{ games: { [igdbId]: { igdbId, name, date?, datePrecision: day\|month\|quarter\|year\|tbd, status: announced\|dated\|released, coverId? } } }`, where `n` is `igdbId % 10`. PS5 games with an upcoming (or just-released) PS5 date, from IGDB's PS5 release dates only, for the watchlist. `date` is the last day of the period for month, quarter and year, and absent for tbd; a vague date is never turned into a day. `status`: `dated` (exact day ahead), `released` (exact day reached; kept 3 days), `announced` (vague or no date). Refreshed daily. |
| `upcoming/events.json` | `{ today, releaseDay: [{ igdbId, name, date }] }`. The release-day event: games whose exact day came in the last 72 hours. The app alerts once per followed game (its local alert follows the same 72 h guard as other alerts); there is no server push for upcoming games, since follows are held on the device. |
| `review.json` | `{ items }`. Open review items (see Admin). This is for people, not the app. |

Without push (it needs the paid Apple Developer Program), the app tells players itself:
1. On launch and in a `BGAppRefreshTask`, it fetches `latest.json`.
2. It posts a local notification for each release of a followed game whose PS5 `PlatformRelease` has an `alert` it has not alerted for yet. `alert.style` is `standard` for every update live on PS5, including a Steam patch taken as out on PS5 (verification `assumed`). A release only the press reports (no Steam post or studio page in `links`) has no `alert`, is not shown, and alerts once Steam or the studio has it. One alert per release id, ever. Like the server, it skips releases whose `alert.from` (when absent, `liveAt`) is more than 72 hours old. `alert.from` is the moment a console-later update went live on PS5, so such an update alerts when it goes live even though Steam posted it a week earlier.
3. That notification uses the same content and `userInfo` (`gameId`, `releaseId`, `verification`, `tag`) as the push payloads below.

To test the notification UI in the simulator: `xcrun simctl push booted co.codeconnectors.playscribe docs/sample-push.apns`.

Games covered: the registry games (`backend/src/sources/registry.json`). Covering a new game takes one entry added to the registry.

## Local server: reading

| Call | Returns |
|---|---|
| `GET /v1/health` | `{ ok, time }` |
| `GET /v1/feed?games=dawnwalker,kcd2&since=<cursor>` | `{ releases: Release[], cursor }`. Releases that changed after `since`, newest announcement first, at most 200. |
| `GET /v1/games/:id` | `Game` |
| `GET /v1/games/:id/releases?limit=50` | `{ releases: Release[] }` |
| `GET /v1/games/:id/since?date=YYYY-MM-DD` | `Rollup` (`src/rollup.ts`, s-09): what changed since a UTC day, from the game's live PS5 updates only. `{ gameId, since, updates, confirmed, likely, counts: { new, fixed, balance, other }, newest?: { releaseId, name, at }, topNew, topFixes, dlc: [{ text, releaseId, at }] (up to 3 each, quoted, newest update first, never a spoiler, a PC-only line or a repeat), withoutNotes }`. `confirmed` counts updates official or reported on PS5, `likely` those assumed from a PC post (bug-141) or pending, not confirmed by the publisher (bug-152): word the second as "Likely on PS5". A PS4 update, an announced row and a PC-only line never count. `dlc` holds new-content lines or update names that mention a DLC, expansion or season: a flag, never a promise. 400 for a bad date, 404 for an unknown game. The static feed has no such file: the app computes it from `games/<id>.json` with the same rules. |
| `GET /v1/releases/:id` | `Release` (ids look like `dawnwalker@1.1`) |
| `GET /v1/games/search?q=dawn` | `{ games: [{ igdbId, name, cover, ps5Release }] }`. Returns 503 without Twitch keys. The app searches its bundled PS5 index instead. |

## Device and follows (parked until push is paid for)

These only matter once APNs is on. For now the app keeps follows on the device.


1. `POST /v1/devices` with
   ```json
   { "apnsToken": "<hex>", "environment": "sandbox", "locale": "en-GB",
     "follows": [{ "gameId": "dawnwalker", "notify": "all" }, { "igdbId": 119171, "notify": "major" }] }
   ```
   `environment` is `sandbox` for Xcode debug builds and `production` for TestFlight and the App Store. `apnsToken` may be left out until the user allows notifications. A follow names our `gameId` or an `igdbId` from the app's PS5 index; the server adds unknown IGDB games on the fly. `notify` is `all`, `major` (major updates only) or `off`.
   Response `201`: `{ deviceId, deviceKey, follows, unknown }`. Keep `deviceKey` in the Keychain; it is shown once.
2. Every later call sends `Authorization: Bearer <deviceKey>`.
   - `PATCH /v1/devices/me` `{ apnsToken?, environment?, locale?, quietHours? }` when the token changes (call it on every launch after `didRegisterForRemoteNotificationsWithDeviceToken`). `apnsToken: null` stops pushes. The app sends `{ apnsToken, environment }` this way before `POST /v1/devices` on every launch that has a key, so a record whose dead token the relay cleared (docs/push-relay.md) takes the token back in place and no second record is made; unchanged, it costs the relay no write.
   - `quietHours` is `{ from, until, timeZone }` (minutes since midnight, `from` may be after `until` to cross midnight, IANA zone) or `null` for none. Inside the window the relay sends `interruption-level: passive` and no `sound`; outside it, or when absent, nothing changes. The app sends it on every change, on launch and after registering.
   - `GET /v1/devices/me/follows` → `{ follows: [{ gameId, notify }] }`
   - `PUT /v1/devices/me/follows` `{ follows: [...] }` replaces the whole list. → `{ follows, unknown }`
   - `DELETE /v1/devices/me` → `204`. Forgets this device: the relay removes the record, APNs token, key and team entry, so the Feed job no longer sees it. Call it when the player switches update alerts off for good or resets the app, then drop the stored `deviceKey`. On the relay a key it no longer knows is also `204` (already gone), so any `204` means done; a missing Authorization header is `401`. Registering again later creates a new device.

   - **Delete my data** (0.8.1, `s-081-delete-my-data`): Settings' row sends `DELETE /v1/devices/me` for every key the phone holds (this install's, and an earlier install's still waiting for its delete) and waits for each answer. A `204`, or a `401` (the relay no longer knows the key), counts as gone and drops that key. Only when every key is gone does the app remove anything on the phone (state file, settings, keychain items, widget snapshot, caches, crash reports, web data, delivered alerts) and return to first run. Offline or any other answer removes nothing and the row says so, so the relay never keeps a token or game list the player was told is gone. A phone with no key sends nothing. Before the first delete the app stops every other call about this device and waits for the ones already out, so a registration answered late is deleted too; if the delete fails, those calls start again. Afterwards the app makes no new record (no `POST /v1/devices` or `POST /v1/follows`, even with alerts allowed) until the player adds a game, which makes one record. Proof that the relay holds nothing: `GET /v1/devices/me` with the old key answers `401`, and relay.test.ts checks that `d:`, `k:`, `t:` and `tm:` are gone. The Feed job empties `push_log` before every publish, so no deleted device id stays in the published state.

Errors are `{ error: "<message>" }` with 400, 401 (bad or missing device key), 404 or 503.

### Source on add (0.7, `s-07-source-on-add`)

A game the player adds that the feed has no page for is read now instead of waiting for the slow rotation.

- `POST` to the relay's `/v1/sources/check` with `{ "igdbId": 329130 }` and nothing else (no device key, no token). Any other field, or an id that is not a whole number from 1 to 99,999,999, is a 400. Answer `202 { "queued": true }`; `429` with `Retry-After` when the game was checked in the last 10 minutes (600), the address made more than 5 a minute (60) or the day's 100 checks are used (3600); `502` when the check could not be started. The route is not a follow: nothing about the device is stored.
- It starts the Feed workflow with `action: check` and the id. The run looks the game up (the feed's own row, else IGDB for its Steam page), reads its sources now, records what it found and publishes, normally within a few minutes (GitHub's queue, not the route, sets the time). A game that has releases then has its `games/<id>.json` as usual and joins the rotation.
- `v1/source-checks.json`: `{ "version": 1, "checks": [{ "igdbId", "gameId", "status", "releaseCount", "checkedAt" }] }`, newest first, at most 500. `status` is `polled` (a source was read; `releaseCount` is what it holds), `no-source` (IGDB lists no Steam page and the registry has none: the source queue reads these) or `unknown` (IGDB has no such game). `checkedAt` is when the Feed looked, so the app can say "Checked, nothing found" with the time. Ids, statuses and times only.

### "Couldn't check" (honest-miss state 3)

An index entry and its `games/<id>.json` (top level, next to `game`) carry `lastSuccessfulCheck` only while the latest read of one of the game's own polled sources failed. That covers its registry sources with `fetch: auto`, or its Steam news page for a game added from the index. The shared press feeds don't count.
- **The value** is the ISO time when all of those sources were last read successfully: the oldest of their last good reads. It's `null` if one of them has never been read. The app shows "Couldn't check for new PS5 updates since <date>" in place of the Checked line.
- **When the key is absent,** every source's latest read worked, or the game has no polled source. The app shows its normal Checked line.
- **The time of the attempt** is kept apart in the backend (`source_state.last_fetched_at`, next to `last_ok_at`). It isn't published, so a quiet run still writes the same files.
- Additive, so older apps ignore it.

### Follow list without alerts (0.5.4, "Help keep my games up to date")

The opt-in in Settings sends the follow list so the Feed job polls those games hourly instead of on the slow rotation. It
works without notification permission and sends **ids only**; the full list of what leaves the phone is the design note
"What leaves the phone" (project files, design/auto-onboarding-0.5.4.md), and the app copy is written from it.

1. `POST /v1/follows` with `{ "follows": [{ "gameId": "dawnwalker" }, { "igdbId": 329130 }] }` and nothing else. Any other
   top-level field, a `notify` level, or an item that is not exactly `{ gameId }` or `{ igdbId }` is a 400, so a build that adds
   a field cannot get through. Response `201`: `{ deviceKey, follows }`. The record holds the ids, the key (hashed), a flag and
   two times; no token, locale, environment or quiet hours. It counts against the same new-device limits as `POST /v1/devices`.
2. `PUT /v1/devices/me/follows` (Bearer `deviceKey`) replaces the ids, same shape and the same 400s. The app sends it when the
   list changes, and otherwise at most once a week as the "still here": the relay rewrites an unchanged list only when the
   record is seven days old, which renews its expiry, so an unchanged weekly call costs the free plan two writes a week.
3. **Expiry.** A record with no token is deleted by the store 90 days after its last write. A push device's record (one with a
   token) is kept as before; clearing its token (`PATCH { apnsToken: null }`) puts it on the same 90-day clock
   and strips the locale, environment, quiet hours, team flag and alert levels, so only the ids, the key, the flag and the two times are left.
   From Sat 2 Jan 2027 12 AM AEDT the relay deletes every record without a token last written before then (bug-279): some phones
   had lost the key to theirs. A phone still using its record gets a 401 on its next call and makes a new one.
4. `DELETE /v1/devices/me` deletes it at once (the Settings switch off, alerts off for good, reset). Same answers as above.
5. A device that also has alerts keeps one record: `PATCH /v1/devices/me { hourly: true | false }` sets the flag on it, and its
   follows (which carry the alert level) join or leave the hourly tier. `POST /v1/follows` is for devices without a registration.
   On a record without a token, `PATCH` takes `hourly` and nothing else (400 otherwise); the alert fields (`environment`,
   `locale`, `quietHours`, `team`) are accepted only in the `PATCH` that also brings `apnsToken`, which turns the record into a
   push device (same key, token added, no expiry). The app never calls `POST /v1/follows` with an empty list: the switch waits
   for the first follow, since every new record spends one of the day's device slots.

The Feed job reads the flag from `GET /admin/devices` (`hourly`, `token: null` for opt-in records), tracks a non-registry game
only while a device with `hourly: true` follows it (`trackedGames`), and scrubs every record before publishing as before.

## Push (parked)

Sent once per release, when its PS5 row becomes live, to followers whose `notify` allows it. Releases more than 72 hours old by then do not push. Every live row gets the same push; `verification` says what told us (`official`, `reported`, `pending` or `assumed`):

```json
{
  "aps": {
    "alert": { "title": "New PS5 update", "body": "The Blood of Dawnwalker has a new PS5 update." },
    "sound": "default", "thread-id": "dawnwalker", "interruption-level": "active", "relevance-score": 1, "mutable-content": 1
  },
  "gameId": "dawnwalker", "releaseId": "dawnwalker@1.1", "kind": "major", "verification": "official",
  "label": "The Blood of Dawnwalker Update 1.1", "day": "2026-12-10", "digest": { "new": 4, "fixed": 12, "balance": 0, "ps5": 0 }
}
```

`mutable-content`, `label` (the update named as the alert names it, `updateLabel`) and `day` (the update's UTC day) are for the app's notification service extension (s-09-comeback-push-reword). For a game the player marked on a break or finished, it rewords the body on the device with the comeback words (ux-acceptance N-4), using `digest.fixed`, `digest.new`, `digest.unsorted` and `notesPending`. `digest.unsorted: true` and `digest.other` (the count of its lines, PC-only not counted) are present only when the update's notes are one single group and no line is typed new, fixed or balance (bug-225): the app must then claim nothing about fixes, and may say "{Game} {update} lists {other} changes.". Both are absent otherwise (`unsorted` is never false); older apps ignore them. Play status never leaves the device, so the relay doesn't know which pushes get reworded. When the extension can't read something, or runs out of time, the body stays as sent. The notes-arrived push is never reworded.

An update that is live on PS5 before any notes exist alerts at once (s-notes-build-seen-alert, N-12): title "New PS5 update", body "No patch notes found yet for {Game} {update name}.", no counts, and `notesPending: true` in the payload. The notes-arrived push below follows when the notes appear. Payloads with notes leave `notesPending` out. A game whose notes no allowed source carries (the registry's `notesGap`, bug-169; the index marks it `notesReadable: false`) alerts, with no notes, as title "New PS5 update", body "{Game} {update name} is out. Playscribe can’t read this game’s notes." (Terry, 17 Dec 2026), with `notesReadable: false` in the payload instead of `notesPending`, and it never gets a notes-arrived push. When the update carries a `ps5Page` link to the studio's own page (not a status page), the second sentence is "Patch notes linked." instead; the words are used only when tapping through shows that link row. (The app shows that row since #1038.) When the update has no such link but the game's registry `notesLink` (the index's `notesLink`) is a general studio page, the second sentence is "Official page linked." (Terry, 17 Dec 2026: he agreed to the linked wording, cmsg_0158fPo4KUquo5U1yUvNer8v8HcJhdxn8S4WzpGQAL16Hs). A likely (assumed or pending) row of such a game keeps the likely words.

A release only the press reports (no Steam post, no studio page) gets no push and no `alert`; there is no Unconfirmed state. It alerts, once, if Steam or the studio later has it.

A later confirmation does not push again.

`apns-collapse-id` is the release id. Topic: `co.codeconnectors.playscribe`.

### Notes arrived push (s-notes-arrived)

Sent once per release, when notes first appear for a release whose PS5 row already went live and pushed without notes (`notesPending: true`); notes that are all PC-only don't count. A release that alerted with notes never gets it, so a release alerts twice at most. It is a second, separate alert: the release push says the update is out, this one says its patch notes were added. Same 72-hour guard as the release push, to followers whose `notify` allows it, and never for a release the player has no row for.

```json
{
  "aps": {
    "alert": { "title": "Notes added", "body": "The Blood of Dawnwalker Update 1.1 now has patch notes." },
    "sound": "default", "thread-id": "dawnwalker", "interruption-level": "active", "relevance-score": 1
  },
  "gameId": "dawnwalker", "releaseId": "dawnwalker@1.1", "kind": "notes-arrived", "verification": "official"
}
```

- Same `gameId` and `releaseId` as the release push, plus `kind: "notes-arrived"`. Title "Notes added"; the body is "{Game} {update name} now has patch notes." (Terry's pick, 8 Dec 2026: alerts are plain and quote nothing from the notes). No counts and no `digest` object. Sound is the release push's (`default`); inside a device's quiet hours the same delivery path sends it passive and silent, and outside them it is a full alert.
- `apns-collapse-id` is `<releaseId>#notes` (the release id cut to 58 bytes first, so the 64-byte cap never drops the suffix), so it never replaces the release push, and a second send for the same release replaces itself. The app never sees it.
- The app routes it like any release alert (N-6): the update page, in whatever pose. Foreground (N-7): no banner; the pill reads "Notes added: <Game> <display name>" and the history is refreshed. It never marks a release unread, so the badge (N-8) is unchanged: an unread release was already counted when it went live, and a read one stays read.
- Sample for the simulator: `xcrun simctl push booted co.codeconnectors.playscribe ios/tools/qa/notes-arrived.apns`.

## Admin (review queue)

On the free setup, people work the review queue from GitHub. Go to Actions → Feed → Run workflow and pick an action:
- `confirm` with a release id and the official source you checked. This makes it official.
- `dismiss` with a review item id from `review.json`.
- `backfill` with a since date reads each source's history: the last 100 Steam posts per game and the press update list back to that date. It runs for up to three hours because the press site asks for 5 seconds between requests.

The local server has the same operations under `/v1/admin`, with `Authorization: Bearer <ADMIN_TOKEN>`.

| Call | What it does |
|---|---|
| `GET /review` | Open review items: official posts awaiting confirmation, Steam posts that mention PS5, and patch links found on news pages. Each carries its release. |
| `POST /releases/:id/platforms/:platform/confirm` | `{ sourceId, status?, version?, sizeBytes?, liveAt?, bundles?, push? }`. A person has checked the official post. Makes the row and its pending facts official, closes the release's review items and, for `ps5`, sends the push (`push: false` marks it sent without sending). `version` must be the console form `XX.YYY.ZZZ`. |
| `POST /review/:id/dismiss` | Closes an item that isn't a PS5 release. |
| `POST /releases` | `{ gameId, title, announcedAt, sourceId, url?, body?, platforms? }`. Manual entry for sources the registry marks `fetch: manual`, such as Dawnwalker's site. Rows start `pending`. |
| `POST /ingest?force=1` | Polls now. Sources still honour robots.txt and stay off after a 403. |
| `GET /sources` | Last poll time, status and error per source. |

## 0.5.0 additions: notes lines and checked date

- `NoteItem.category: new|fixed|balance|other` is the kind of change a notes line is, derived from its Steam section title ("New Features", "Bug Fixes", "Balance Changes"…); `other` when the title says nothing. Missing in older data: treat as `other`. Fixes win when a title says both.
- `Release.ps4: true` (optional, absent otherwise) marks a PS4 patch for a game that plays on PS5 through backward compatibility. Label it "PS4 update"; the release still has a PS5 row (live, reported) with no version. Older apps ignore the key.
- `NoteItem.pcOnly: boolean` marks a notes line that is only about PC. The app may fold these lines into a group; it never turns a release into "PC only".
- `Field.checkedAt` is the time of the latest fetch that read the fact. PS5 `version` is never a PC number.

## Feed health and data quality (0.5.0)

Each ingest run reports a source that has failed three polls in a row (`source_state.fail_streak`) as an error annotation and in the workflow summary. After export it checks the feed: a PC version is never the PS5 version, no source names appear in user-facing text, and every game in `v1/index.json` has a release or an official link. A failed check fails the run before the feed is published. Games with no readable official source carry `links` in `sources/registry.json` (official site, patch-notes page), which overrides IGDB's in `info/<n>.json`.

## Release digest: "Since you last looked" (0.5.0, roadmap item 6)

Every `Release` in `latest.json` and `games/<id>.json` carries `digest: { new, fixed, balance, other, ps5, topNew? }`, derived from its notes on read. The counts cover lines a PS5 player can use (PC-only lines are left out); `ps5` is how many name PS5 or PS5 Pro. `topNew` (at most 3 lines, each 120 characters or fewer) is present only when the headings are clean: the lines sit under a heading that names new content and make up most of the release's new lines. Otherwise show counts only. There is no download size (too few releases carry one). The catch-up screen sums `digest` over the releases newer than the player's last visit. Additive: the 0.2.0 app ignores it.

## Every event the feed can raise (0.5.0)

The app holds follows on the device and reads static JSON, so an "event" is a change it detects in a file it already fetches. Nothing is pushed from the server while push is parked.

| Event | Where it appears | Fields the app reads | When it fires | 72 h rule |
|---|---|---|---|---|
| **Update live on PS5** | `latest.json`, `games/<id>.json`: a release whose PS5 `PlatformRelease` has `alert` | `alert.style` (`standard`), `alert.from`, `liveAt`, `verification` (`official`, `assumed`, `reported`), release `id`, `gameId`, `kind`, `displayName`, `notes` | A followed game gains a PS5 row with `status: live` and an `alert` the device has not alerted for. One alert per release id, ever. A press-only report has no `alert`. | Skipped when `alert.from` (else `liveAt`) is over 72 h old. The release is then marked read. |
| **Console-later update goes live** | Same release, later: PS5 `status` moves `announced` to `live`, `alert` appears | `alert.from` = the moment it went live (about a week after Steam), `liveAt` stays Steam's date | A Steam post said consoles get it later; a week on the backend takes it as live | Counted from `alert.from`, so it alerts once, on time, though Steam posted it earlier. |
| **Notes revised** | Same release `id`, higher `revision` and new `updatedAt` | `revision`, `notes` | A source edits its post | No alert. The app refreshes the page. |
| **PS5 fact confirmed** | Same release: PS5 `verification` moves to `official` or `reported` | `version`, `sizeBytes`, `verification` | A studio post or person confirms | No alert (the update alerted when it went live). |
| **Known issue opened or addressed** | `games/<id>.json` `issues[]` | `id` (stable), `text`, `status` (`open`, `addressed`), `firstReleaseId`, `addressedBy`, `addressedAt` | An issue appears in a release's "Known issues"; a later release's fixes mention it | Proposed for the app (not built yet): alert a followed issue once when `addressedAt` is within 72 h; an older one just shows as addressed. |
| **Release day** | `upcoming/events.json` `releaseDay[]` (and `upcoming/<n>.json` `status: released`) | `igdbId`, `name`, `date` | A followed upcoming game's exact PS5 date has come | Listed while the date is within 72 h (kept 3 days); the app should alert once per game (not built yet). |
| **Release date firmed or moved** | `upcoming/<n>.json` entry changes `datePrecision` or `date` | `date`, `datePrecision` (`day`, `month`, `quarter`, `year`, `tbd`), `status` (`announced`, `dated`, `released`) | IGDB's PS5 date gains or changes precision | No alert; shown on the watchlist. A vague date is never turned into a day. |
| **News headline** | `news/<id>.json` | `title`, `date`, `url` (opens in the browser) | A new item for a tracked game | Headlines only, no alert. |

`checkedAt` on every `Field` moves whenever a fetch re-reads the same fact, so "checked <date>" advances without any of the events above.

## Contract with the 0.2.0 app

`src/contract.ts` encodes every place the 0.2.0 Swift decoders throw (unknown `Platform`, `ReleaseKind`, `KindBasis`, `PlatformStatus`; wrong types; missing `id`, `gameId`, `displayName`, `kind`, `announcedAt`, `notes`, `sourceIds`, `platforms`; unparseable dates or URLs; a null `latest.json` `updatedAt`). Unknown extra keys are safe. After export, `latest.json` and `games/<id>.json` are checked and a failure stops the run before publish; `info/<n>.json` problems are warnings, since one bad URL stops the app decoding that whole shard. Rules are refreshed from the Swift models when the oldest app in use changes. It found a live bad URL in `info/38.json` (an IGDB website with a space), now filtered when the shard is built.

## Upcoming entries: never blank, and date moves (0.5.0)

Each `upcoming/<n>.json` entry also carries, when IGDB has them: `summary` (cut to 300 characters at a word, ends with an ellipsis), `genres` (at most 3), `trailerId` (a YouTube id; a video named like a trailer, else the first), and `hypes` (IGDB's count of people waiting; a sort key for "Coming to PS5", never shown). A game that is not in the bundled catalogue therefore opens with a description and a trailer, not a blank page.

`move`, `{ kind: delayed|earlier|dated, previousDate?, previousPrecision, movedAt }`, is present for 14 days after a real change in the date, found by comparing with the previous run: a later day, or an exact day that became vague or tbd, is `delayed`; an earlier exact day is `earlier`; a vague or tbd date that became an exact day is `dated`. A vague date that only narrows ("Q4" to "November") is not a move. Show it as "Delayed from March" or "Now dated"; the app has no need to store anything.

### Push alert payload: digest counts (r050-richer-alerts)

Alert copy (Terry's pick, 8 Dec 2026, checked by Ezra): the title says what happened ("New PS5 update", or "Notes added" for notes-arrived) and the body names the game once: "{Game} has a new PS5 update.", "No patch notes found yet for {Game} {update name}.", or "{Game} {update name} now has patch notes." An update whose PS5 row is assumed or pending (seen only on Steam, or a post that doesn't name PS5) alerts as title "New update", body "{Game} {update name} is out on PC and likely on PS5." (product owner, 16 Dec 2026), with or without notes; `notesPending` is still set when it has none. No "See what changed." Over 110 characters the update's name is dropped ("{Game} has a new PS5 update. No patch notes found yet.", "Patch notes for {Game} are here."), never the game's. Nothing is quoted from the notes, so no heading, spoiler or half sentence reaches a banner. The app's own alert uses the same strings.

### Quiet hours on the relay (r050-quiet-hours-push)

`POST /v1/devices` and `PATCH /v1/devices/me` accept `quietHours: { from, until, timeZone } | null` (whole minutes after local midnight, `from` may be after `until` to cross midnight, IANA zone; `from == until` or an unknown zone is a 400; `null` clears; an absent field leaves it as is). Stored as three columns on the device: a window and a zone, no identity, and the zone (not an offset) so daylight saving is right. When a push is sent, a device whose local time is inside `[from, until)` gets `interruption-level: passive` and no `sound`; the copy, `thread-id`, 72-hour guard and once-only claim are unchanged. A device with no window behaves as before. The relay Worker's own TestFlight crash and feedback alerts to team devices follow the same window (passive, no sound).

### PS Plus monthly games: `v1/plus.json` (r050-plus-card)

Hand-curated, never fetched: playstation.com's terms bar automated access, so a person (Ezra) types the month's lineup from Sony's public announcement into `backend/src/sources/plus.json` once a month. Names and dates only, no copied text. The export validates it (a bad file fails the run) and publishes it unchanged:

```json
{ "version": 1, "months": [
  { "month": "2026-11", "from": "2026-11-04", "until": "2026-12-01",
    "games": [ { "name": "Some Game" }, { "name": "Another", "gameId": "kcd2" } ] } ] }
```

`months` is newest first. `from` and `until` are the first and last day the lineup can be claimed (dates, inclusive). `gameId` is set only when the game is one the app tracks, so the card can link to its page. `coverId` (optional) is an IGDB image id for a title the app's bundled PS5 index has no cover for; the card shows it as the game's cover, and shows the name plate when there is none. **A cover must match the exact product, or the field is empty and the app draws the name plate** (Iris): never a nearby game's art, so a bundle like "Tomb Raider 4-6 Remastered", which IGDB lists only as three separate games, has no `coverId` until official bundle art exists. A title in the index always uses the index's cover. The export fills `coverId` itself for any lineup game without one (typed or auto-read months), by exact title match against IGDB's PS5 games (roman numerals count as digits, so "Resident Evil 4" matches an IGDB entry named "Resident Evil IV"); the answer is remembered, and a title IGDB cannot match keeps the name plate. The app shows the card for the month whose window contains today (or the newest month inside its last 3 days as "Last chance") and hides it when `months` is empty or none matches. Decoders must ignore unknown keys.
