import { readFileSync } from 'node:fs'
import { hotGameIds, hotPollMs, launchingGameIds } from '../hot.ts'
import { now, tx, type DB } from '../db.ts'
import { Blocked, allowedByRobots, type FetchFn } from '../http.ts'
import { registry, type SourceDef } from '../registry.ts'
import { isPopular } from '../popular.ts'
import { isAboutAnotherGame } from '../newsAbout.ts'
import { namesOtherGame } from '../launches.ts'
import * as store from '../store.ts'
import { exactPs5Day, hasLoosePs5Date } from '../ps5Day.ts'
import type { PlatformStatus, Post } from '../types.ts'
import newsSources from '../sources/news-sources.json' with { type: 'json' }
import { fetchPosts, looksLikePatch, type PageOpts } from './adapters.ts'
import { isAnnouncementTitle, isTestBuildPost, pcScopedPost, pcTitledPost, statedLiveTime } from './claims.ts'
import { classify, consoleVersionOf, pcBuildTitle, nameRelease, ps5LiveStated, ps5CoveredLine, ps5NamedAsCovered, ps5SizeOf, ps5StatusOf, sizeBytesOf, allSizesOf } from './classify.ts'
import { IGDB_REV, type Igdb } from './igdb.ts'
import { extractNotes, mentionsPs4, mentionsPs5, ps5PageOf, isPromoTitle } from './notes.ts'

// The poll job from docs/ps5-patch-data.md. Rules that matter:
//  - An official source that names PS5 decides its PS5 row. When the post says outright that
//    the update is live on PS5 (ps5LiveStated) the row is official at once (Terry, 2026-10-26:
//    press-only reports should be rare); otherwise it is `pending` until a person confirms it (confirm.ts).
//  - Press (trust: secondary) fills PS5 facts as `reported`. A press report that an update is live
//    earns no alert and is not shown until Steam or the studio has it; it never makes a row official.
//  - Steam is the source of truth for updates (Terry, 2026-10-27): every Steam patch is taken as out
//    on PS5 too (verification `assumed`, alerted like any other) unless the post says PS5 gets it later
//    or not at all, the game's Steam version is a separate PC port, or the post predates the PS5
//    release. A Steam post that says the update is live on PS5 makes the PS5 row official. Each
//    release keeps the Steam post and the studio's PS5 page for it (links), when one is found.
//  - Each source is polled at most hourly; robots.txt and 403s switch it off.

export interface IngestDeps {
  db: DB
  fetchFn: FetchFn
  igdb: Igdb | null
  log?: (msg: string) => void
  /** Backfill: rows this same post made earlier under the old rules are corrected (store.repairOwnLiveAt, dropOwnPs5Row). */
  repairClaims?: boolean
}

export interface IngestSummary {
  polled: string[]
  skipped: string[]
  errors: { sourceId: string; error: string }[]
  created: string[]
  revised: string[]
  review: number
  /** Auto-onboarding: auto games polled this run, and whether the time budget cut the slice short. */
  auto?: number
  autoStopped?: boolean
  /** News headlines hidden by the promo rule this run (new posts), so a jump shows in the job log (Nadia, r054). */
  newsHidden?: number
  /** PS5 claims withheld this run by the r050 rules, so their real cost shows in the job log: held to a stated time, test build, PC-scoped. */
  held?: { stated: number; testBuild: number; pcScoped: number; announcement: number }
  /** Backfill repairs this run (feed-log-lines-to-step): releases dropped, and announcement releases kept because other posts feed them. */
  backfill?: { dropped: number; kept: number }
}

/** What the job log may print: it is public, so the sources read and left for later are counts, and only a source that failed is named (t-081). */
export const publicSummary = (s: IngestSummary) => ({ ...s, polled: s.polled.length, skipped: s.skipped.length })

const MIN_POLL_MS = 55 * 60_000

const norm = (s: string) => {
  const n = s
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[®™]/g, '')
    .replace(/'s\b/g, 's')
    .replace(/[^a-z0-9]+/g, ' ')
    .replace(/\bii\b/g, '2')
    .replace(/\biii\b/g, '3')
    .replace(/\biv\b/g, '4')
    .replace(/\bvi\b/g, '6')
    .replace(/\bvii\b/g, '7')
    .trim()
  // "The Witcher 3" matches "Witcher 3"; "The Finals" keeps its "the", or it would match any final.
  return ` ${/^the \S+ \S/.test(n) ? n.slice(4) : n} `
}

/** Does the text name the game (or one of its aliases), and not one of the games it must not be confused with? */
export const matchesGame = (name: string, text: string, opts: { aliases?: string[]; exclude?: string[]; tags?: string[] } = {}) => {
  // norm() glues a possessive to its word ("Assassin's Creed" is "assassins creed"), so "Gran Turismo 7's Free PS5 Update" read "gran turismo 7s"
  // and never matched Gran Turismo 7: its 10 Dec update never became a row. The text is also read with the possessive taken off.
  const ts = [norm(text), norm(text.replace(/['\u2019]s\b/gi, ' '))]
  if ((opts.exclude ?? []).some((x) => ts.some((t) => t.includes(norm(x))))) return false
  const names = [name, ...(opts.aliases ?? [])].map(norm).filter((n) => n.trim().length >= 3)
  return names.some((n) => ts.some((t) => t.includes(n))) || (opts.tags ?? []).some((tag) => names.includes(norm(tag)))
}

const matchesPost = (game: Record<string, any>, post: Post) => {
  const reg = registry.games[game.id]
  return matchesGame(game.name, post.title, { aliases: reg?.aliases, exclude: reg?.exclude, tags: post.tags })
}

/**
 * bug-213: a headline names the game with the longest name it contains. "Control Resonant gets a photo mode" names CONTROL Resonant,
 * not Control; "The Wolf Among Us 2 is delayed" names that game, not Among Us. `names` are the normalised names and aliases of every
 * game we know; the game's own phrase is the longest of its names the headline contains, and a longer known name that contains
 * that phrase and is also in the headline means the headline is about that other game.
 */
export const namesAllGames = (db: DB) => {
  const out = new Set<string>()
  for (const r of db.prepare('SELECT name FROM games').all() as { name: string }[]) out.add(norm(r.name))
  for (const g of Object.values(registry.games) as Record<string, any>[]) for (const a of g.aliases ?? []) out.add(norm(a))
  return [...out].filter((n) => n.trim().length >= 3)
}

export const isAboutLongerName = (game: Record<string, any>, title: string, names: string[]) => {
  const reg = registry.games[game.id]
  // The possessive is taken off: "Path of Exile 2's 1.0 patch notes" reads "path of exile 2s" and hid the longer name (bug-314).
  const t = norm(title.replace(/['\u2019]s\b/gi, ' '))
  const phrase = [game.name, ...(reg?.aliases ?? [])]
    .map(norm)
    .filter((n) => n.trim().length >= 3 && t.includes(n))
    .sort((a, b) => b.length - a.length)[0]
  if (!phrase) return false
  return names.some((n) => n.length > phrase.length && n.includes(phrase) && t.includes(n))
}

/**
 * bug-216 (Jun, beta 8: Hades II got a Zelda story): a press headline that only mentions the game in passing is not news about it.
 * Two patterns, both with the name past the opening words of the headline: the name sits right after a comparison ("the best farming
 * simulator since Stardew Valley", "looks like Minecraft"), or it describes a person ("Hades 2 director is optimistic", "says former
 * Destiny 2 dev"; a plural or a verb like explains keeps the story: "Witcher 3 dev explains the remaster" is about the game). A headline that opens with the game's name is never a passing mention.
 */
// "with" and "and" count too: "Honkai: Star Rail Fills Time Before Major PS5 Update with Zenless Zone Zero Crossover" is Honkai's story, not Zenless's.
const PASSING_BEFORE = /\b(since|like|than|unlike|inspired by|vs|versus|compared to|similar to|clone of|rivals?|with)\s*(the)?\s*$/
const ROLE_AFTER = /^(crossover|collab|collaboration|lead|director|creator|developer|designer|artist|composer|dev|studio|boss|founder|ceo|animator|writer|veteran)(\s+(says?|said|is|are|was|thinks|believes|predicts|criticizes|calls)\b|\s*$)/
/** A game that once carried a number it dropped: "Overwatch 2" in a headline is Overwatch, not a sequel. */
const RENAMED = new Set(['overwatch'])
export const isPassingMention = (game: Record<string, any>, title: string, others: string[] = []) => {
  const reg = registry.games[game.id]
  // bug-314: names the game and is about another one, wherever the name stands; or is about a numbered sequel ("Subnautica 2 is…" on Subnautica).
  if (isAboutAnotherGame([game.name, ...(reg?.aliases ?? [])], title, others) || (!RENAMED.has(game.id) && namesOtherGame(game.name, title))) return true
  const t = norm(title)
  const hits = [game.name, ...(reg?.aliases ?? [])]
    .map(norm)
    .filter((n) => n.trim().length >= 3 && t.includes(n))
    .map((n) => ({ n, k: t.indexOf(n) }))
    .sort((a, b) => a.k - b.k)
  const first = hits[0]
  if (!first || first.k <= 3) return false
  const before = t.slice(0, first.k)
  const after = t.slice(first.k + first.n.length).trim()
  return PASSING_BEFORE.test(before) || ROLE_AFTER.test(after)
}

/** Names and aliases of the games the press writes about: the hand-kept ones and the top 300. */
const writtenAbout = (db: DB) =>
  (db.prepare('SELECT id, name, igdb_id FROM games').all() as { id: string; name: string; igdb_id: number | null }[])
    .filter((g) => registry.games[g.id] || isPopular(g.igdb_id))
    .flatMap((g) => [g.name, ...((registry.games[g.id] as Record<string, any> | undefined)?.aliases ?? [])])

/** Removes press news rows whose headline only mentions the game in passing (bug-216). */
export const pruneMentionedNews = (db: DB) => {
  const press = Object.entries(newsSources.sources as Record<string, { newsOnly?: boolean }>).filter(([, v]) => v.newsOnly).map(([id]) => id)
  if (!press.length) return []
  const rows = db.prepare(`SELECT n.game_id AS gameId, n.url, n.title, g.name FROM news n JOIN games g ON g.id = n.game_id WHERE n.source_id IN (${press.map(() => '?').join(',')})`).all(...press) as { gameId: string; url: string; title: string; name: string }[]
  const del = db.prepare('DELETE FROM news WHERE game_id = ? AND url = ?')
  const others = writtenAbout(db)
  const gone = rows.filter((r) => isPassingMention({ id: r.gameId, name: r.name }, r.title, others))
  for (const r of gone) del.run(r.gameId, r.url)
  return gone
}

/** Removes press news rows (not Steam, not a studio feed) whose headline names a longer known game than the one it is filed under. */
export const pruneMisfiledNews = (db: DB) => {
  const names = namesAllGames(db)
  const press = Object.entries(newsSources.sources as Record<string, { newsOnly?: boolean }>).filter(([, v]) => v.newsOnly).map(([id]) => id)
  if (!press.length) return []
  const rows = db.prepare(`SELECT n.game_id AS gameId, n.url, n.title, g.name FROM news n JOIN games g ON g.id = n.game_id WHERE n.source_id IN (${press.map(() => '?').join(',')})`).all(...press) as { gameId: string; url: string; title: string; name: string }[]
  const del = db.prepare('DELETE FROM news WHERE game_id = ? AND url = ?')
  const gone = rows.filter((r) => isAboutLongerName({ id: r.gameId, name: r.name }, r.title, names))
  for (const r of gone) del.run(r.gameId, r.url)
  return gone
}

/** Press status from the headline first ("Live Now", "Next Week"), then the article. */
export const pressStatusOf = (title: string, body: string, publishedAt?: string): PlatformStatus => {
  if (/\b(live|out|available|downloading|rolling out|released|arrives?|lands?|drops?|deployed|now)\b/i.test(title) && !/\b(next week|soon|upcoming|incoming|on the way|tomorrow|teased|planned|will)\b/i.test(title))
    return 'live'
  if (/\b(next week|soon|upcoming|incoming|on the way|tomorrow|teased|planned|will|detailed|dated|confirmed for|coming)\b/i.test(title)) return 'announced'
  // "Fills Time Before Major PS5 Update": the update is the thing still to come, not this article.
  if (/\bbefore\s+(?:the\s+|a\s+|its\s+)?(?:next\s+|big\s+|major\s+)*(?:ps5\s+)?(?:update|patch)\b/i.test(title)) return 'announced'
  // "The next major update, due out on 10th December, will include…": a date still ahead is an announcement, never a release that is out
  // (Push Square, 5 Dec: Gran Turismo 7's 10 Dec update would otherwise have read live five days early).
  if (datedAhead(body.slice(0, 400), publishedAt)) return 'announced'
  return ps5StatusOf(body.slice(0, 600) || title)
}
const MONTHS = '(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\\.?'
/** True when the text promises a release on a date that is on or after the day the article was published (a recap of a past date is not an announcement). */
const datedAhead = (text: string, publishedAt?: string): boolean => {
  const m = DATED_AHEAD.exec(text)
  if (!m) return false
  if (!publishedAt) return true
  const d = /(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?([a-z]{3})[a-z]*\.?|([a-z]{3})[a-z]*\.?\s+(\d{1,2})/i.exec(m[0].replace(/^[^\d a-z]*\b(?:due(?:\s+out)?|set\s+to\s+\w+|will\s+(?:be\s+)?\w+|arrives?|releases?|launch\w*)\s+(?:on\s+)?(?:the\s+)?/i, ''))
  if (!d) return true
  const mon = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'].indexOf((d[2] ?? d[3]!).toLowerCase())
  const day = Number(d[1] ?? d[4])
  if (mon < 0) return true
  const at = new Date(publishedAt)
  const y = at.getUTCFullYear()
  // The article's own year, or the next one when the month has already gone by in it (a December article promising "10 January").
  const cand = [Date.UTC(y, mon, day), Date.UTC(y + 1, mon, day)]
  const dayStart = Date.UTC(y, at.getUTCMonth(), at.getUTCDate())
  return cand[0]! >= dayStart || cand[1]! - dayStart < 120 * 86400e3 && at.getUTCMonth() - mon > 6
}
const DATED_AHEAD = new RegExp(`\\b(?:due(?:\\s+out)?|set\\s+to\\s+(?:launch|release|arrive)|will\\s+(?:be\\s+released|launch|arrive|release)|arrives?|releases?|launch(?:es|ing)?)\\s+(?:on\\s+)?(?:the\\s+)?(?:\\d{1,2}(?:st|nd|rd|th)?\\s+(?:of\\s+)?${MONTHS}|${MONTHS}\\s+\\d{1,2})`, 'i')

/**
 * bug-317: the day a press article says an update will reach PS5 ("due out on 10th December", "will get this major update on 14th October,
 * 2026", "the PS5 update landing on 9th May 2024"), as an ISO time; null when it gives none, or only a past or far one. Only a sentence about
 * the update counts: not one about another platform alone, a sale, a show or a beta; and two different days give none (Quinn on #1223). Without it the row
 * read "announced" for ever: two Gran Turismo 7 updates stood that way long after their day. 20:00 UTC, so a row never goes live before the
 * update has had its whole day to arrive.
 */
export const pressStatedDate = (text: string, publishedAt: string): string | null => {
  const from = new Date(publishedAt)
  const dayStart = Date.UTC(from.getUTCFullYear(), from.getUTCMonth(), from.getUTCDate())
  const days = new Set<number>()
  const about = text.split(/[.!?;](?:\s|$)|\n/).filter((x) => UPDATE_WORD.test(x) && !NOT_THE_UPDATE.test(x) && (!OTHER_MACHINE.test(x) || /\b(?:ps5|ps4|playstation)\b/i.test(x)))
  for (const m of about.flatMap((x) => [...x.matchAll(STATED_DAY)])) {
    const mon = MONTH_KEYS.indexOf((m[2] ?? m[3]!).slice(0, 3).toLowerCase())
    const day = Number(m[1] ?? m[4])
    const years = m[5] ? [Number(m[5])] : [from.getUTCFullYear(), from.getUTCFullYear() + 1]
    for (const y of years) {
      const at = Date.UTC(y, mon, day)
      if (new Date(at).getUTCDate() === day && at >= dayStart && at - dayStart <= 92 * 86400e3) days.add(at)
    }
  }
  return days.size === 1 ? new Date([...days][0]! + 20 * 3600e3).toISOString() : null
}
const UPDATE_WORD = /\b(?:updates?|patch|hotfix|versions?|v?\d+\.\d+)\b/i
const OTHER_MACHINE = /\b(?:pc|xbox|switch|steam|mac|mobile|ios|android)\b/i
const NOT_THE_UPDATE = /\b(?:sales?|discount|showcase|awards|state of play|livestream|stream|tournament|concert|movie|film|series|beta|demo|pre-orders?|physical)\b/i
const MONTH_KEYS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec']
const STATED_DAY = new RegExp(`\\b(?:due|arriv(?:es|ing)|releas(?:es|ing)|launch(?:es|ing)|land(?:s|ing)|coming|set\\s+to|slated|will\\s+(?:be|get|launch|arrive|release|land|receive))\\b[^.!?\\n]{0,60}?\\bon\\s+(?:the\\s+)?(?:(\\d{1,2})(?:st|nd|rd|th)?\\s+(?:of\\s+)?(${MONTHS})|(${MONTHS})\\s+(\\d{1,2})(?:st|nd|rd|th)?)(?:,?\\s+(20\\d\\d))?\\b`, 'gi')

/**
 * Press articles read before the rule above kept no date. Each date here is the article's own, read on 2 Jan 2027: the row takes it while it is still
 * announced with no date. Final Fantasy XVI 1.33: "has landed … is now available for download", on the article's day.
 */
const PRESS_DATES: Record<string, string> = {
  'gt7@major-2026-10-05': '2026-10-14T20:00:00.000Z',
  'gt7@major-2026-12-05': '2026-12-10T20:00:00.000Z',
  'honkai-star-rail@major-2026-12-14': '2026-12-23T20:00:00.000Z',
  'ff16@patch-2024-05-02': '2024-05-09T20:00:00.000Z',
  'ff16@1.33': '2024-06-06T20:00:00.000Z',
}

/** Registry games are always tracked (hourly). Any other game joins the hourly tier while a device that opted in to "Help keep
 *  my games up to date" (devices.hourly, the relay's flag) follows it; a push-only device's follows address alerts, nothing more.
 *  A derived game in its launch window (hot.ts) is tracked too, so its day-one patch does not wait for the auto slice. */
export const trackedGames = (db: DB, at = new Date()) => {
  const launching = launchingGameIds(db, at)
  return db.prepare(`SELECT * FROM games WHERE id IN (${Object.keys(registry.games).map(() => '?').join(',') || "''"})
    OR id IN (${store.HOURLY_FOLLOWED})
    OR id IN (${launching.map(() => '?').join(',') || "''"})`).all(...Object.keys(registry.games), ...launching) as Record<string, any>[]
}

/**
 * Backfill only: derived (auto-onboarded) games that already have a PS5 row. Their stored rows came from the slice's single
 * newest-posts read, so a rule change reaches them only if the backfill reads their history too (r050-feed-ps5-claim-fixes:
 * 2,166 of the 2,259 games with a PS5 row are derived).
 */
export const autoRepairGames = (db: DB, tracked: Set<string>) =>
  (db.prepare(`SELECT * FROM games WHERE auto > 0 AND auto <> 2 AND steam_app_id IS NOT NULL
    AND id IN (SELECT r.game_id FROM releases r JOIN platform_releases p ON p.release_id = r.id AND p.platform = 'ps5') ORDER BY id`).all() as Record<string, any>[]).filter((g) => !tracked.has(g.id))

/** Derived (auto) games that a backfill names, whether or not they hold a PS5 row yet. */
export const namedAutoGames = (db: DB, ids: string[], tracked: Set<string>) =>
  ids.length
    ? (db.prepare(`SELECT * FROM games WHERE auto > 0 AND auto <> 2 AND steam_app_id IS NOT NULL AND id IN (${ids.map(() => '?').join(',')}) ORDER BY id`).all(...ids) as Record<string, any>[]).filter((g) => !tracked.has(g.id))
    : []

export const sourcesFor = (game: Record<string, any>): SourceDef[] => {
  const reg = registry.games[game.id]
  if (reg) return reg.sources
  if (!game.steam_app_id) return []
  return [{ id: `steam-${game.steam_app_id}`, kind: 'steamNews', url: `https://store.steampowered.com/feeds/news/app/${game.steam_app_id}/`, platforms: ['pc'], trust: 'official', fetch: 'auto', ps5Signal: 'explicit' }]
}

/** No native PS5 release known by that day: no date, a date known only to a period, or a day still ahead. */
const beforePs5 = (g: Record<string, any>, at: string) => {
  const day = exactPs5Day(g)
  return !day || at.slice(0, 10) < day
}

/** Writes the registry games, filling ids, covers, key art and PS5 release dates from IGDB when it is configured. */
export const seedGames = async (deps: IngestDeps) => {
  for (const [id, g] of Object.entries(registry.games)) {
    const existing = store.getGameRow(deps.db, id)
    let info = null
    // Ask IGDB once per game, and again while its PS5 date is missing or still ahead (it can move or sharpen).
    const today = new Date().toISOString().slice(0, 10)
    if (deps.igdb && (!existing?.cover_image_id || existing.artwork_image_id == null || !existing.ps5_release || hasLoosePs5Date(existing) || existing.ps5_release >= today || (existing.igdb_rev ?? 0) < IGDB_REV || (existing.full_release && existing.full_release >= today))) {
      const steamSource = g.sources.find((s) => s.kind === 'steamNews')
      const appid = steamSource ? Number(steamSource.url.match(/\/app\/(\d+)/)?.[1]) : null
      try {
        info = g.igdbId ? await deps.igdb.byId(g.igdbId) : appid ? await deps.igdb.bySteamAppId(appid) : null
      } catch (e) {
        deps.log?.(`igdb ${id}: ${(e as Error).message}`)
      }
    }
    const igdbId = g.igdbId ?? info?.igdbId
    // A game that joins the hand registry after auto-onboarding found it: the auto row hands its IGDB id over.
    if (igdbId && store.releaseIgdbIdFromAuto(deps.db, igdbId, id)) deps.log?.(`${id}: took IGDB ${igdbId} over from an auto row`)
    store.upsertGame(deps.db, {
      id,
      name: g.name,
      igdbId,
      coverImageId: info?.coverImageId,
      artworkImageId: info?.artworkImageId,
      squareCoverImageId: info?.squareCoverImageId,
      steamAppId: info?.steamAppId,
      ps5Release: info?.ps5Release,
      ps5ReleasePrecision: info?.ps5ReleasePrecision,
      ...(info ? { eaSince: info.eaSince, fullRelease: info.fullRelease, fullReleasePrecision: info.fullReleasePrecision, igdbRev: IGDB_REV } : {}),
      firstRelease: info?.firstRelease,
      ps5TitleIds: g.ps5TitleIds,
    })
    // An auto row promoted into the hand registry under its own id would otherwise stay retired (auto = 2) and drop out of the feed.
    if (store.claimHandRow(deps.db, id)) deps.log?.(`${id}: hand registry took over its auto row`)
  }
}

/** The registry's hand-confirmed PS5 updates (bug-342), put in at the top of every Feed run, after the games are seeded. */
export const confirmPs5 = (deps: Pick<IngestDeps, 'db' | 'log'>): void => {
  const confirmed = store.applyPs5Confirmed(deps.db, Object.fromEntries(Object.entries(registry.games).filter(([, g]) => g.ps5Confirmed).map(([id, g]) => [id, g.ps5Confirmed!])))
  if (confirmed) deps.log?.(`ingest: ${confirmed} PS5 updates confirmed from the registry`)
}

/** A press report of a version this many days before the stored release of that number, or PS5_RECYCLED_DAYS after it, is a different patch. */
const PS5_ERA_GAP_DAYS = 45
const PS5_RECYCLED_DAYS = 365
const BLOCK_RETRY_MS = 24 * 3600e3
const due = (db: DB, s: SourceDef, force: boolean, minMs = MIN_POLL_MS) => {
  const st = db.prepare('SELECT * FROM source_state WHERE source_id = ?').get(s.id) as Record<string, any> | undefined
  if (s.fetch !== 'auto') return false
  // A block (403/429, or robots.txt) is retried politely, one request every BLOCK_RETRY_MS, and cleared by a success.
  // Push Square's 403 on 2026-10-31 was sticky: the press list was never read again, so no press report arrived after it.
  if (st?.blocked && Date.now() - Date.parse(st.last_fetched_at ?? 0) < BLOCK_RETRY_MS) return false
  if (force) return true
  return !st?.last_fetched_at || Date.now() - Date.parse(st.last_fetched_at) >= minMs
}

const recordState = (db: DB, sourceId: string, status: number, error: string | null, blocked = false) =>
  db
    .prepare(
      `INSERT INTO source_state (source_id, last_fetched_at, last_status, last_error, blocked, fail_streak, last_ok_at)
         VALUES (?1, ?2, ?3, ?4, ?5, CASE WHEN ?3 = 200 THEN 0 ELSE 1 END, CASE WHEN ?3 = 200 THEN ?2 END)
       ON CONFLICT (source_id) DO UPDATE SET last_fetched_at = excluded.last_fetched_at, last_status = excluded.last_status,
         last_error = excluded.last_error, blocked = excluded.blocked,
         fail_streak = CASE WHEN excluded.last_status = 200 THEN 0 ELSE fail_streak + 1 END,
         last_ok_at = COALESCE(excluded.last_ok_at, last_ok_at)`,
    )
    .run(sourceId, now(), status, error, blocked ? 1 : 0)

/** The name's last word is the number the post itself lists for PC ("update 1.2.11" with "PC (1.2.11)"): only then is it a PC number to drop. */
export const pcNumberIsTitled = (name: string, body: string) => {
  const num = name.match(/\s(v?\d+(?:\.\d+)+)$/i)?.[1]?.replace(/^v/i, '')
  return !!num && new RegExp(`\\bPC\\s*[:(–-]?\\s*\\(?v?${num.replace(/\./g, '\\.')}(?![\\d.])`, 'i').test(body)
}

const poll = async (deps: IngestDeps, s: SourceDef, summary: IngestSummary, opts: PageOpts = {}): Promise<Post[] | null> => {
  try {
    // Steam's and Bluesky's public APIs are not websites: robots.txt does not apply to them; the Statuspage feed and others are checked.
    if (s.kind !== 'steamNews' && s.kind !== 'bluesky' && !(await allowedByRobots(deps.fetchFn, s.url))) {
      recordState(deps.db, s.id, 0, 'disallowed by robots.txt', true)
      summary.errors.push({ sourceId: s.id, error: 'disallowed by robots.txt; set fetch to manual' })
      return null
    }
    const posts = await fetchPosts(deps.fetchFn, s, { ...opts, seen: (id) => store.isSeen(deps.db, s.id, id) })
    recordState(deps.db, s.id, 200, null)
    summary.polled.push(s.id)
    return posts
  } catch (e) {
    const blocked = e instanceof Blocked
    recordState(deps.db, s.id, blocked ? e.status : 0, (e as Error).message, blocked)
    summary.errors.push({ sourceId: s.id, error: blocked ? `${(e as Error).message}; set fetch to manual` : (e as Error).message })
    return null
  }
}

const handlePost = (deps: IngestDeps, game: Record<string, any>, s: SourceDef, post: Post, summary: IngestSummary, ps4 = false) => {
  const { db } = deps
  const text = `${post.title}\n${post.body}`
  const track = (r: { id: string; created: boolean; revised: boolean }) => {
    if (r.created) summary.created.push(r.id)
    else if (r.revised) summary.revised.push(r.id)
    return r.id
  }
  const review = (releaseId: string | null, reason: string) => {
    const res = store.addReviewItem(db, { releaseId, gameId: game.id, platform: 'ps5', reason, sourceId: s.id, url: post.url, title: post.title })
    summary.review += Number(res.changes)
  }

  if (s.kind === 'html') {
    review(null, 'sourceLink')
    return null
  }

  let naming = nameRelease(post.title, post.publishedAt)
  // A title that is only the PC build number ("Update - 12.1.247768", with "BUILD: 12.1.247768" in the post) is just "Update": the
  // number is a PC build, not a PS5 version, and the date row tells the updates apart. The stored key keeps the number (bug-056).
  const pcBuildNamed = s.kind === 'steamNews' && pcBuildTitle(post.title, post.body)
  if (pcBuildNamed) naming = { ...naming, displayName: naming.displayName.replace(/\s+\S+$/, '') || 'Update' }
  // A studio post that lists its own PlayStation 5 build ("PlayStation 5 (1.200.011) Xbox Series (1.2.0.11) PC (1.2.11)") while its title
  // carries the PC number ("update 1.2.11") is just "Update": the PC number is never shown as a PS5 version; the PS5 row keeps its own.
  if (!pcBuildNamed && s.kind === 'rss' && s.trust === 'official' && consoleVersionOf(post.body) && pcNumberIsTitled(naming.displayName, post.body))
    naming = { ...naming, displayName: naming.displayName.replace(/\s+\S+$/, '') || 'Update' }
  // A status page says when an update went live (the Completed entry), never what changed: its maintenance sentence is not patch notes (bug-100, Fortnite).
  const notes = s.kind === 'statuspage' ? [] : extractNotes(post.body, 'Changes', s.kind === 'steamNews' && beforePs5(game, post.publishedAt))
  const kind = () =>
    classify({ title: post.title, notes, announcedAt: post.publishedAt, previousAnnouncedAt: store.previousAnnouncedAt(db, game.id, post.publishedAt), platformReleaseDate: exactPs5Day(game) })

  if (s.trust === 'secondary') {
    // Press: attach to the release it reports on, or record a silent update.
    if (!looksLikePatch(post.title)) return null
    // The same version number months or years apart is a different patch (PS5 "1.03" in 2023, the PC port's "1.03" in 2025):
    // beyond PS5_ERA_GAP_DAYS the press report gets its own release, keyed by version and date, so history stays true.
    const sameKey = db.prepare('SELECT id, announced_at FROM releases WHERE game_id = ? AND version_key = ?').get(game.id, naming.versionKey) as { id: string; announced_at: string } | undefined
    // Press earlier than the stored patch by more than 45 days (PS5 era before a PC port), or later by more than a year (a recycled
    // version number). A port that merely lags by weeks or months is still the same patch.
    const gapDays = sameKey ? (Date.parse(sameKey.announced_at) - Date.parse(post.publishedAt)) / 86400e3 : 0
    const apart = gapDays > PS5_ERA_GAP_DAYS || gapDays < -PS5_RECYCLED_DAYS
    const byKey = apart ? undefined : sameKey
    if (apart) naming = { ...naming, versionKey: `${naming.versionKey}-${post.publishedAt.slice(0, 10)}` }
    // By date only when one side has no version: "Patch 1.7" is never the release "Update 1.6".
    const dateKey = /^[a-z]+-\d{4}-\d{2}-\d{2}$/
    const near = byKey
      ? null
      : (db
          .prepare(
            `SELECT id, version_key FROM releases WHERE game_id = ? AND ABS(julianday(announced_at) - julianday(?)) <= 3
             ORDER BY ABS(julianday(announced_at) - julianday(?))`,
          )
          .all(game.id, post.publishedAt, post.publishedAt) as { id: string; version_key: string }[]).find((r) => dateKey.test(naming.versionKey) || dateKey.test(r.version_key))
    // The same patch under another spelling of its version ("1.4" and "1.4.0"), announced within 3 days.
    const alike = byKey || near ? null : store.equivalentRelease(db, game.id, naming.versionKey, post.publishedAt)
    const releaseId =
      byKey?.id ??
      near?.id ??
      alike?.id ??
      // A press headline is the site's words, not a release name: without a version it is just a PS5 update.
      track(store.upsertRelease(db, { gameId: game.id, versionKey: naming.versionKey, displayName: /^[a-z]+-\d{4}-/.test(naming.versionKey) ? (ps4 ? 'PS4 update' : 'PS5 update') : naming.displayName, kind: 'silent', kindBasis: 'inferred', announcedAt: post.publishedAt, notes: [], sourceId: s.id, ps4 }))
    if (byKey || near || alike) store.addSource(db, releaseId, s.id)
    // A PS4 build number is never a PS5 version.
    const version = ps4 ? null : consoleVersionOf(text, { ps5Only: true })
    const size = sizeBytesOf(post.body) ?? sizeBytesOf(post.title)
    // A PS5-aware report joining a release once labelled PS4 means the game now has a native version: the label goes.
    if (!ps4) db.prepare('UPDATE releases SET ps4 = 0 WHERE id = ? AND ps4 = 1').run(releaseId)
    const status = pressStatusOf(post.title, post.body, post.publishedAt)
    store.upsertPlatform(db, releaseId, 'ps5', {
      status,
      verification: 'reported',
      version: version ? store.field(version, 'reported', s.id) : null,
      sizeBytes: size ? store.field(size, 'reported', s.id) : null,
      liveAt: status === 'live' ? store.field(post.publishedAt, 'reported', s.id) : null,
    })
    const due = status === 'announced' ? pressStatedDate(`${post.title}. ${post.body.slice(0, 700)}`, post.publishedAt) : null
    // A re-read that now says announced (a preview once taken as live) also clears the time the live reading gave, or promoteStated would make it live again.
    // The article's own date for it goes in its place, and promoteStated takes the row live once that day is over (bug-317).
    if (status === 'announced') db.prepare("UPDATE platform_releases SET live_at = ? WHERE release_id = ? AND platform = 'ps5' AND verification = 'reported'").run(JSON.stringify(due ? store.field(due, 'reported', s.id) : null), releaseId)
    return releaseId
  }

  // A studio post that says the update is live on PS5: official without a person, so the release
  // is On PS5 and its pending review items are closed.
  // A post that gives a later time ("at 02:00 UTC on November 10 the updates ... will be available") is official too,
  // but the row is announced, dated to that time, until it passes (store.promoteStated).
  const stated = statedLiveTime(text, post.publishedAt)
  const held = (k: 'stated' | 'testBuild' | 'pcScoped' | 'announcement') => {
    const h = (summary.held ??= { stated: 0, testBuild: 0, pcScoped: 0, announcement: 0 })
    h[k]++
    deps.log?.(`ps5 claim withheld (${k}) ${game.id}: ${post.title}`)
  }
  const officialPs5 = (releaseId: string, ps5Only = true) => {
    db.prepare('UPDATE releases SET ps4 = 0 WHERE id = ? AND ps4 = 1').run(releaseId)
    const version = consoleVersionOf(text, { ps5Only })
    // A PC source's size is the PC download: only one written next to PS5 is ours.
    const pcSource = s.platforms.every((p) => p === 'pc')
    const size = ps5SizeOf(text, pcSource)
    if (pcSource && deps.repairClaims) store.repairOwnPs5Size(db, releaseId, s.id, size ? store.field(size, 'official', s.id) : null, allSizesOf(text))
    const input = {
      status: stated ? ('announced' as const) : ('live' as const),
      verification: 'official' as const,
      version: version ? store.field(version, 'official', s.id) : null,
      sizeBytes: size ? store.field(size, 'official', s.id) : null,
      liveAt: store.field(stated ?? post.publishedAt, 'official', s.id),
    }
    if (stated) held('stated')
    if (deps.repairClaims) store.repairOwnLiveAt(db, releaseId, s.id, post.publishedAt, input.liveAt, input.status)
    store.upsertPlatform(db, releaseId, 'ps5', input)
    if (stated) return
    store.preferOfficialDate(db, releaseId)
    db.prepare(`UPDATE review_items SET resolved_at = ?, resolution = 'autoConfirmed' WHERE release_id = ? AND platform = 'ps5' AND resolved_at IS NULL`).run(now(), releaseId)
  }
  // A studio's own post that names PS5 is that update's PS5 page; a Steam post may link to one.
  const links = () => (s.kind === 'steamNews' ? { steamNotes: post.url, ps5Page: ps5PageOf(post.body) ?? undefined } : { ps5Page: post.url })

  const pcOnly = s.platforms.every((p) => p === 'pc')
  const namesPs5 = s.ps5Signal === 'always' || mentionsPs5(text)
  if (!pcOnly && !namesPs5) return null // an official multi-platform post that doesn't name PS5 says nothing about PS5
  // A PTB, public test, test build, beta or preview is not a release: no PS5 claim from it at all.
  const testBuild = isTestBuildPost(post.title)
  // An announcement headline ("the next major update ... releases on Dec. 23") is news; its release comes with its notes.
  if (isAnnouncementTitle(post.title)) {
    held('announcement')
    if (deps.repairClaims) {
      const old = (db.prepare('SELECT release_id FROM seen_posts WHERE source_id = ? AND post_id = ?').get(s.id, post.postId) as { release_id: string | null } | undefined)?.release_id
      const dropped = old ? store.dropAnnouncementRelease(db, old, s.id, post.publishedAt) : null
      if (old) {
        deps.log?.(dropped ? `backfill: dropped ${old}, an announcement` : `backfill: kept ${old} (other posts feed it), removed only its announcement PS5 row`)
        const b = (summary.backfill ??= { dropped: 0, kept: 0 })
        if (dropped) b.dropped++
        else b.kept++
      }
    }
    return null
  }
  if (!pcOnly && testBuild) {
    held('testBuild')
    return null
  }

  const k = kind()
  // A studio or Steam post spelling a version another way ("1.4.0" for "1.4") joins the release already stored.
  // A number reused a year or more later is a new patch (Hades II's Early Access "Patch 2", 2024, and "Post-Launch Patch 2", 2026).
  const freshKey = store.recycledVersionKey(db, game.id, naming.versionKey, post.publishedAt, PS5_RECYCLED_DAYS)
  // An empty post with no version (Where Winds Meet's "BABE WAKE UP it's the wwm anniversay update", an image the day after Update
  // 2.4's notes) is about the release this source posted notes for in the 3 days before: it joins that one, not a new empty release.
  const joins = !plainPostBody(post.body) && /^[a-z]+-\d{4}-\d{2}-\d{2}$/.test(freshKey) ? store.notedReleaseBefore(db, game.id, s.id, post.publishedAt, 3) : null
  const versionKey = joins?.version_key ?? store.equivalentRelease(db, game.id, freshKey, post.publishedAt)?.version_key ?? freshKey
  const releaseId = track(store.upsertRelease(db, { gameId: game.id, versionKey, displayName: naming.displayName, kind: k.kind, kindBasis: k.kindBasis, announcedAt: post.publishedAt, notes, sourceId: s.id }))
  if (deps.repairClaims && pcBuildNamed && store.renameRelease(db, releaseId, naming.displayName)) deps.log?.(`backfill: renamed ${releaseId} to "${naming.displayName}", a PC build number`)

  if (pcOnly) {
    store.upsertPlatform(db, releaseId, 'pc', { status: 'live', verification: 'official', liveAt: store.field(post.publishedAt, 'official', s.id) })
    store.addLinks(db, releaseId, links())
    // A test build, or a post listing other platforms' builds without PlayStation, says nothing about PS5.
    if (testBuild || ((pcScopedPost(text) || pcTitledPost(post.title)) && !ps5LiveStated(text))) {
      held(testBuild ? 'testBuild' : 'pcScoped')
      if (deps.repairClaims) store.dropOwnPs5Row(db, releaseId, s.id, post.publishedAt)
      return releaseId
    }
    if (ps5LiveStated(text)) officialPs5(releaseId)
    else if (!registry.games[game.id]?.steamIsPcPort && !game.steam_is_pc_port && !(game.ps5_release && post.publishedAt.slice(0, 10) < game.ps5_release) && !(hasLoosePs5Date(game) && !store.hasStatedLivePs5(deps.db, game.id)) && !(ps5DatelessFromIndex()?.has(game.igdb_id) && !store.hasStatedPs5(deps.db, game.id))) {
      // Taken as out on PS5 too, unless the post says otherwise. Never the PC version or size: those are PC facts.
      // A later time stated in the post holds the row as announced until then.
      const status = stated ? 'announced' : ps5StatusOf(text)
      // The studio's own notes name PS5 as covered ("Fixed a crash on PS5", never a platform list or a later date): official, dated the post's day.
      if (!stated && status === 'live' && ps5NamedAsCovered(text) && !store.heldByStatedTime(db, releaseId, s.id)) {
        officialPs5(releaseId)
        return releaseId
      }
      const liveAt = stated ? store.field(stated, 'assumed', s.id) : status === 'live' ? store.field(post.publishedAt, 'assumed', s.id) : null
      if (stated) held('stated')
      if (deps.repairClaims) store.repairOwnLiveAt(db, releaseId, s.id, post.publishedAt, liveAt, status)
      // An earlier post of this release held the row until a time it stated: a later plain post (a hotfix note minutes after) does not release it.
      const heldBefore = !stated && store.heldByStatedTime(db, releaseId, s.id)
      if (!heldBefore) store.upsertPlatform(db, releaseId, 'ps5', { status, verification: 'assumed', liveAt })
      if (mentionsPs5(text)) review(releaseId, 'steamMentionsPs5')
    }
    return releaseId
  }
  store.addLinks(db, releaseId, links())

  // An official account or status page that is only about PS5 (or ships to every platform at once) and says the update is live
  // ("Patch 2.09 ... is now live", a completed downtime) does not need to name PS5 to make the PS5 row official.
  const liveHere = s.publishedIsLive ? s.ps5Signal === 'always' && s.trust === 'official' && !stated && !/\b(coming soon|upcoming|will be released|release date)\b/i.test(post.title) : s.ps5Signal === 'always' && s.trust === 'official' && !stated && !/\b(coming soon|soon|will be|upcoming|certification|later|next week|expected)\b/i.test(text) && ps5StatusOf(text) !== 'announced' && /\b(now live|is live|live now|out now|now out|available now|now available|rolling out|deployed|is out|has been completed|has been released)\b/i.test(text)
  // The same account giving a later time for the update ("An update will be implemented starting from September 4, 2026 8:00 (UTC)",
  // Dragon Ball: Sparking! ZERO's notices) is official too: held announced until that time, then live (store.promoteStated).
  const statedHere = s.ps5Signal === 'always' && s.trust === 'official' && !!stated && ps5StatusOf(text) !== 'notPlanned'
  if (!s.alwaysPending && (ps5LiveStated(text) || liveHere || statedHere)) {
    officialPs5(releaseId, s.ps5Signal !== 'always')
    return releaseId
  }
  const status = ps5StatusOf(text)
  const version = consoleVersionOf(text, { ps5Only: s.ps5Signal === 'always' })
  const size = ps5SizeOf(text)
  store.upsertPlatform(db, releaseId, 'ps5', {
    status,
    verification: 'pending',
    version: version ? store.field(version, 'pending', s.id) : null,
    sizeBytes: size ? store.field(size, 'pending', s.id) : null,
    liveAt: status === 'live' ? store.field(post.publishedAt, 'pending', s.id) : null,
  })
  review(releaseId, 'officialPost')
  return releaseId
}

/** A sale or merch headline is not news: hidden and logged for Quinn (r054-news-promo-merch-filter). */
/**
 * A studio sometimes posts the full patch notes a day or two before the update is out, headed as news ("Check out what's coming to
 * Cyberpunk 2077 in the Edgerunners 2 Update!", tagged patchnotes by the studio), then a short "is out now" post with a trailer and a link.
 * The release is the "out now" post, as it must be, but its notes are the fuller earlier post's (bug-099: Cyberpunk 2.5 showed the
 * stream announcement). Used only when the earlier post is the studio's own patchnotes-tagged post, is within a week, names the same
 * update number, and holds clearly more note lines than the release post.
 */
export const previewNotesBody = (post: Post, all: Post[]): string | null => {
  const version = post.title.match(/\b\d+\.\d+(?:\.\d+)*\b/)?.[0]
  if (!version) return null
  const own = extractNotes(post.body).reduce((n, sec) => n + sec.items.length, 0)
  let best: { body: string; n: number } | null = null
  for (const c of all) {
    if (c === post || !c.news || !c.tags?.includes('patchnotes')) continue
    const age = Date.parse(post.publishedAt) - Date.parse(c.publishedAt)
    if (!(age > 0 && age <= 7 * 86400e3)) continue
    if (!c.title.includes(version) && !c.body.includes(version)) continue
    const n = extractNotes(c.body).reduce((k, sec) => k + sec.items.length, 0)
    if (n >= 5 && n >= own * 3 && (!best || n > best.n)) best = { body: c.body, n }
  }
  return best?.body ?? null
}

const popularAutoGames = (db: DB, skip: Set<string>) =>
  (db.prepare('SELECT * FROM games WHERE auto = 1').all() as Record<string, any>[]).filter(
    (g) => !skip.has(g.id) && isPopular(g.igdb_id) && (/\S\s+\S/.test(String(g.name).trim()) || String(g.name).trim().length >= 9),
  )

const addNewsUnlessPromo = (deps: IngestDeps, summary: IngestSummary, gameId: string, post: Post) => {
  if (isPromoTitle(post.title)) {
    summary.newsHidden = (summary.newsHidden ?? 0) + 1
    deps.log?.(`news hidden (promo) ${gameId}: ${post.title}`)
    return
  }
  store.addNews(deps.db, gameId, post)
}

export interface IngestOpts {
  force?: boolean
  /** Backfill: read each source's history back to this date (Steam's last 100 posts, press list pages). */
  until?: string
  /** Poll only the hot set (hot.ts), at the shorter hot interval, and skip the shared press sources. */
  hot?: boolean
  /** Only these games (ids; a derived game is repaired only when named), and no shared press sources: a backfill that must touch nothing else. */
  games?: string[]
  /** A backfill that only drops and repairs rows that exist: no new release and no new news item is created (bug-060). */
  noNewReleases?: boolean
  /** With `games`: a derived game that is named is polled like a tracked one (a one-game check through the relay). */
  named?: boolean
  /** Auto-onboarding: how many auto games (store.nextAutoSlice) to poll after the tracked ones, 0 for none. */
  autoSlice?: number
  /** Auto-onboarding: stop the slice once the whole run has taken this long (the job has a 20 min limit). */
  autoBudgetMs?: number
}

/** A post's text with Steam's BBCode, HTML and image tokens taken out: empty when the post is only pictures. */
const plainPostBody = (body: string) => body.replace(/\[\/?[^\]]*\]|<[^>]+>|\{STEAM_CLAN_IMAGE\}\S*/g, ' ').trim()

export const runIngest = async (deps: IngestDeps, opts: IngestOpts = {}): Promise<IngestSummary> => {
  if (opts.until) deps = { ...deps, repairClaims: true }
  const summary: IngestSummary = { polled: [], skipped: [], errors: [], created: [], revised: [], review: 0 }
  // feed-hot-run-slow: how long each phase took, printed as one line at the end (durations only).
  const timings: [string, number][] = []
  let mark = performance.now()
  const lap = (phase: string) => {
    const t = performance.now()
    timings.push([phase, t - mark])
    mark = t
  }
  const hot = hotGameIds(deps.db)
  const tracked = trackedGames(deps.db).filter((g) => (!opts.hot || hot.has(g.id)) && (!opts.games || opts.games.includes(g.id)))
  const repairOnly = new Set<string>()
  if (opts.named && opts.games && !opts.until) tracked.push(...namedAutoGames(deps.db, opts.games, new Set(tracked.map((t) => t.id))))
  if (opts.until && !opts.hot) {
    // A backfill with games named reads a derived game whenever it is named (bug-060: rows of games with no PS5 row were never reached).
    const repair = opts.games ? namedAutoGames(deps.db, opts.games, new Set(tracked.map((t) => t.id))) : autoRepairGames(deps.db, new Set(tracked.map((t) => t.id)))
    for (const g of repair) (tracked.push(g), repairOnly.add(g.id))
  }
  const games = tracked
  // bug-309: a derived game read only because it is launching keeps no news and matches no press headline, as in the auto slice: thousands of
  // news files would swell the feed branch. A game a player added from search or follows, one named in this run, and one that already has news keep theirs.
  const launching = new Set(launchingGameIds(deps.db))
  const keepsNews = new Set([...store.hourlyFollowedIds(deps.db), ...store.newsKeepingIds(deps.db), ...(opts.games ?? [])])
  const launchOnly = (g: Record<string, any>) => g.auto === 1 && launching.has(g.id) && !isPopular(g.igdb_id) && !keepsNews.has(g.id)
  // Press headlines (news only) also match the top-300 games that were onboarded automatically, so a big game whose own
  // publisher we may not read still shows what the press reports (bug-195). A one-word name under 9 letters ("Control",
  // "Journey") would match any headline, so those stay out.
  const pressGames = games.filter((g) => !launchOnly(g))
  const pressNewsGames = [...pressGames, ...popularAutoGames(deps.db, new Set(pressGames.map((g) => g.id)))]
  const allNames = namesAllGames(deps.db)
  const others = writtenAbout(deps.db)
  lap('games')

  for (const game of games) {
    // One Steam request each for the derived games a backfill repairs: spaced out, so the whole pass stays polite.
    if (repairOnly.has(game.id)) await new Promise((r) => setTimeout(r, 250))
    for (const s of sourcesFor(game)) {
      if (!due(deps.db, s, !!opts.force, hot.has(game.id) ? hotPollMs(s.kind) : MIN_POLL_MS)) {
        summary.skipped.push(s.id)
        continue
      }
      const posts = await poll(deps, s, summary, { until: opts.until })
      // Oldest first, so hotfix inference sees the release before it.
      for (const post of (posts ?? []).sort((a, b) => a.publishedAt.localeCompare(b.publishedAt))) {
        // A backfill re-reads official posts already seen, so new rules apply to old releases; reading
      // is idempotent. Press posts are not re-read (each costs a page at the site's Crawl-delay).
      // A game being added now gets the news its earlier unasked reads saw and did not store (addNews ignores a url it has).
      if (opts.named && !opts.until && post.news && s.kind === 'steamNews' && s.trust === 'official' && store.isSeen(deps.db, s.id, post.postId)) tx(deps.db, () => addNewsUnlessPromo(deps, summary, game.id, post))
      if (store.isSeen(deps.db, s.id, post.postId) && !(opts.until && s.trust === 'official')) continue
        if (post.news) {
          tx(deps.db, () => {
            if (s.kind === 'steamNews' && s.trust === 'official' && 'steamNews' in newsSources.sources && !repairOnly.has(game.id) && !launchOnly(game) && !opts.noNewReleases) addNewsUnlessPromo(deps, summary, game.id, post)
            // Backfill: an earlier rule made a release from this news-only post (a preview, a stream, an announcement): drop it.
            const old = deps.repairClaims ? (deps.db.prepare('SELECT release_id FROM seen_posts WHERE source_id = ? AND post_id = ?').get(s.id, post.postId) as { release_id: string | null } | undefined)?.release_id : null
            if (old) {
              const dropped = store.dropAnnouncementRelease(deps.db, old, s.id, post.publishedAt)
              deps.log?.(dropped ? `backfill: dropped ${old}, news not a release` : `backfill: kept ${old} (other posts feed it), removed only its PS5 row`)
              const b = (summary.backfill ??= { dropped: 0, kept: 0 })
              if (dropped) b.dropped++
              else b.kept++
            }
            store.markSeen(deps.db, s.id, post.postId, null)
          })
          continue
        }
        // Repair only: a post that made no release before makes none now.
        if (opts.noNewReleases && !(deps.db.prepare('SELECT release_id FROM seen_posts WHERE source_id = ? AND post_id = ?').get(s.id, post.postId) as { release_id: string | null } | undefined)?.release_id) continue
        tx(deps.db, () => {
          const before = deps.repairClaims ? (deps.db.prepare('SELECT release_id FROM seen_posts WHERE source_id = ? AND post_id = ?').get(s.id, post.postId) as { release_id: string | null } | undefined)?.release_id : null
          const preview = s.kind === 'steamNews' ? previewNotesBody(post, posts ?? []) : null
          const releaseId = handlePost(deps, game, s, preview ? { ...post, body: preview } : post, summary)
          store.markSeen(deps.db, s.id, post.postId, releaseId)
          if (before && releaseId && before !== releaseId && (store.dropSupersededRelease(deps.db, before, releaseId, s.id) || store.dropJoinedEmptyRelease(deps.db, before, releaseId, s.id))) {
            deps.log?.(`backfill: dropped ${before}, superseded by ${releaseId}`)
            ;(summary.backfill ??= { dropped: 0, kept: 0 }).dropped++
          }
        })
      }
    }
  }

  lap('tracked')
  // Auto-onboarding (0.5.4): a rotating slice of the derived games, Steam only, oldest poll first. One request each, so
  // the slice is the run's cost ceiling; a game that gets a patch joins the 14-day hot set and is then polled hourly.
  if (!opts.hot && !opts.until && (opts.autoSlice ?? 0) > 0) {
    const started = Date.now()
    const tracked = new Set(games.map((g) => g.id))
    for (const game of store.nextAutoSlice(deps.db, opts.autoSlice!, tracked)) {
      if (opts.autoBudgetMs && Date.now() - started > opts.autoBudgetMs) { summary.autoStopped = true; break }
      const [s] = sourcesFor(game)
      if (!s) continue
      summary.auto = (summary.auto ?? 0) + 1
      store.markAutoPolled(deps.db, game.id)
      if (!due(deps.db, s, false)) { summary.skipped.push(s.id); continue }
      const posts = await poll(deps, s, summary, {})
      for (const post of (posts ?? []).sort((a, b) => a.publishedAt.localeCompare(b.publishedAt))) {
        // News headlines are kept for hand-registered games and popular-list games (bug-195); thousands of other news files would swell the feed branch.
        // A popular game's news-only posts seen before that rule are stored too (addNews ignores a url it has), so its News fills in within one cycle.
        if (post.news && isPopular(game.igdb_id)) tx(deps.db, () => addNewsUnlessPromo(deps, summary, game.id, post))
        if (store.isSeen(deps.db, s.id, post.postId)) continue
        if (post.news) { tx(deps.db, () => store.markSeen(deps.db, s.id, post.postId, null)); continue }
        tx(deps.db, () => store.markSeen(deps.db, s.id, post.postId, handlePost(deps, game, s, post, summary)))
      }
    }
  }

  lap('auto')
  for (const s of opts.hot || opts.games ? [] : registry.shared) {
    if (!due(deps.db, s, !!opts.force)) {
      summary.skipped.push(s.id)
      continue
    }
    const posts = await poll(deps, s, summary, { until: opts.until })
    for (const post of (posts ?? []).sort((a, b) => a.publishedAt.localeCompare(b.publishedAt))) {
      // A backfill also reads again a press post that made no release, so a matching rule fixed since reaches it (the 5 Dec
      // Gran Turismo 7 article, seen on 5 Dec and dropped because "7's" never matched the game).
      // A backfill re-reads every press post, so a rule that has changed also corrects what an old rule made (a crossover filed under the
      // wrong game, 14 Dec). Only the last 30 days are read again in full (each costs a page at the site's Crawl-delay); older ones just lose a row the rules no longer match.
      const seenBefore = store.isSeen(deps.db, s.id, post.postId)
      const pressRecheck = !!opts.until && s.kind === 'pressIndex'
      const recent = Date.now() - Date.parse(post.publishedAt) < 30 * 86400e3
      if (seenBefore && !pressRecheck) continue
      if (opts.until && post.publishedAt < opts.until) continue
      // Shared feeds cover every game: a post counts only if it names the game and reads like a patch;
      // a press list counts only posts about PS5.
      // A news-listed shared feed's non-patch posts that name a tracked game are news headlines (title, date, link); the
      // press outlets' news feeds (newsOnly in news-sources.json) are news only; Push Square's patch articles come through the press index.
      const newsOnly = (newsSources.sources as Record<string, { newsOnly?: boolean }>)[s.id]?.newsOnly === true
      if (s.id in newsSources.sources && (!looksLikePatch(post.title) || newsOnly)) {
        tx(deps.db, () => {
          for (const g of pressNewsGames.filter((g) => matchesPost(g, post) && !isAboutLongerName(g, post.title, allNames) && !isPassingMention(g, post.title, others))) addNewsUnlessPromo(deps, summary, g.id, post)
          store.markSeen(deps.db, s.id, post.postId, null)
        })
        continue
      }
      const namesPs5 = mentionsPs5(post.title) || (post.tags ?? []).some((t) => /^PS5$/i.test(t))
      // A PS4 patch counts for a game that plays on PS5 by backward compatibility: no native PS5 release, or the post
      // predates it (docs/ps5-patch-data.md). It is stored on the PS5 row and labelled ps4 on the release. This holds for
      // every shared source, so a PS4-only post from an RSS feed is never stored as a PS5 update.
      const aboutPs4 = !namesPs5 && (mentionsPs4(post.title) || (post.tags ?? []).some((t) => /^PS4$/i.test(t)))
      const aboutPs5 = !aboutPs4 && (s.kind !== 'pressIndex' || namesPs5)
      const playsOnPs5 = (g: Record<string, any>) => beforePs5(g, post.publishedAt)
      // Only the press path labels ps4; an official shared post (PlayStation Blog) is about PS5 or it is left alone.
      const ps4Ok = aboutPs4 && s.trust === 'secondary'
      const matched = looksLikePatch(post.title) && (aboutPs5 || ps4Ok) ? pressGames.filter((g) => matchesPost(g, post) && !isPassingMention(g, post.title) && (aboutPs5 || playsOnPs5(g))) : []
      if (pressRecheck && seenBefore) {
        for (const g of games) if (!matched.includes(g) && store.dropUnmatchedPressRelease(deps.db, g.id, s.id, post.publishedAt)) deps.log?.(`backfill: dropped press row of ${g.id} dated ${post.publishedAt.slice(0, 10)}, the headline is not about it`)
        if (!recent && !store.seenWithoutRelease(deps.db, s.id, post.postId)) continue
      }
      let full = post
      if (matched.length && post.expand) {
        try {
          full = { ...post, ...(await post.expand()) }
        } catch (e) {
          summary.errors.push({ sourceId: s.id, error: `${post.url}: ${(e as Error).message}` })
          continue // not marked seen, so the next run tries again
        }
      }
      tx(deps.db, () => {
        let releaseId: string | null = null
        for (const game of matched) releaseId = handlePost(deps, game, s, full, summary, ps4Ok) ?? releaseId
        store.markSeen(deps.db, s.id, post.postId, releaseId)
      })
    }
  }
  lap('shared')
  const folded = store.mergeSilentDuplicates(deps.db)
  lap('mergeDuplicates')
  if (folded) deps.log?.(`ingest: folded ${folded} press-only duplicates into the release they report`)
  const noPs5Date = ps5DatelessFromIndex()
  const undated = noPs5Date ? store.dropAssumedPs5Undated(deps.db, [...noPs5Date]) : 0
  if (undated) deps.log?.(`ingest: dropped ${undated} Steam-assumed PS5 rows of games the index gives no PS5 or PS4 date (bug-107)`)
  const dropped = store.dropPreLaunchPs5(deps.db)
  lap('dropPreLaunch')
  if (dropped) deps.log?.(`ingest: dropped ${dropped} Steam-assumed PS5 rows dated before the game's PS5 launch`)
  const pcTitled = store.dropPcTitledAssumedPs5(deps.db, pcTitledPost)
  lap('dropPcTitled')
  if (pcTitled) deps.log?.(`ingest: dropped ${pcTitled} Steam-assumed PS5 rows whose update name is for the PC build (bug-142)`)
  const named = store.promoteAssumedNamedOnPs5(deps.db, ps5CoveredLine)
  lap('promoteNamed')
  if (named) deps.log?.(`ingest: ${named} Steam-assumed PS5 rows now official, their notes name PS5 as covered (bug-141)`)
  // After the promotion: a row whose notes name PS5 is official by now, so it stays (Quinn on #1217).
  const loose = store.dropAssumedPs5LooseDate(deps.db)
  if (loose) deps.log?.(`ingest: dropped ${loose} Steam-assumed PS5 rows of games dated only to a month, quarter or year (bug-308)`)
  const ps4Since = ps4SinceFromIndex()
  if (ps4Since) {
    const relabelled = store.labelPreLaunchPs4(deps.db, ps4Since)
    if (relabelled) deps.log?.(`ingest: labelled ${relabelled} press-reported releases dated before the PS5 era as PS4 updates`)
  } else deps.log?.('ingest: PS5 index not readable, skipped the PS4 relabel pass (fail closed)')
  lap('ps4Relabel')
  const pruned = store.pruneNews(deps.db, isPromoTitle)
  // bug-213: press headlines stored under the shorter-named game before the longest-name rule (Control / CONTROL Resonant) leave it.
  const misfiled = pruneMisfiledNews(deps.db)
  if (misfiled.length) deps.log?.(`ingest: removed ${misfiled.length} press headlines filed under a game with a shorter name than the one they name`)
  // bug-216: and the ones that only mention the game in passing (a comparison, a person) leave too.
  const mentioned = pruneMentionedNews(deps.db)
  if (mentioned.length) deps.log?.(`ingest: removed ${mentioned.length} press headlines that only mention the game in passing`)
  lap('pruneNews')
  for (const r of pruned) deps.log?.(`news hidden (promo, pruned) ${r.gameId}: ${r.title}`)
  deps.log?.(`ingest: news hidden (promo) ${summary.newsHidden ?? 0} new, ${pruned.length} pruned`)
  store.applyKnownBuilds(deps.db, Object.fromEntries(Object.entries(registry.games).filter(([, g]) => g.ps5Builds).map(([id, g]) => [id, g.ps5Builds!])))
  store.setPressDates(deps.db, PRESS_DATES)
  const promoted = store.promoteAnnounced(deps.db, new Date(), !!opts.until) + store.promoteStated(deps.db, new Date(), !!opts.until)
  lap('promote')
  const settled = store.settleOldAnnouncements(deps.db)
  lap('settle')
  if (settled) deps.log?.(`ingest: ${settled} press announcements older than 30 days, with a later PS5 release live, now read as live`)
  for (const line of countLines(summary, { heldRows: store.heldPs5Rows(deps.db), derivedRead: (summary.auto ?? 0) + repairOnly.size, promoted })) deps.log?.(line)
  deps.log?.(timingLine(timings))
  deps.log?.(`ingest: polled ${summary.polled.length}, new ${summary.created.length}, revised ${summary.revised.length}, review +${summary.review}, errors ${summary.errors.length}`)
  return summary
}

/**
 * The count lines every run prints to the job log, zeros included (feed-log-lines-to-step), so Quinn can check dropped
 * against kept and the r050 holds (#466) show: claims withheld by kind, PS5 rows held announced until a stated time,
 * backfill releases dropped and kept, derived (auto-onboarded) games read, and console-later promotions.
 */
export const countLines = (summary: IngestSummary, n: { heldRows: number; derivedRead: number; promoted: number }) => {
  const h = summary.held ?? { stated: 0, testBuild: 0, pcScoped: 0, announcement: 0 }
  const b = summary.backfill ?? { dropped: 0, kept: 0 }
  return [
    `ingest: claims withheld: ${h.stated} held to a stated time, ${h.testBuild} test builds, ${h.pcScoped} PC-scoped, ${h.announcement} announcements`,
    `ingest: held rows: ${n.heldRows} PS5 rows announced until a stated time`,
    `ingest: backfill: dropped ${b.dropped}, kept ${b.kept}`,
    `ingest: derived games read: ${n.derivedRead}`,
    `ingest: promoted ${n.promoted} console-later Steam updates to live`,
  ]
}

/** One job-log line with each runIngest phase's duration (feed-hot-run-slow). */
export const timingLine = (timings: [string, number][]) =>
  `ingest: timings ${timings.map(([p, ms]) => `${p} ${ms < 10 ? ms.toFixed(1) : Math.round(ms)} ms`).join(', ')}; total ${Math.round(timings.reduce((n, [, ms]) => n + ms, 0))} ms`

// One ingest at a time per process, whether the scheduler or an admin call started it.
let running: Promise<IngestSummary> | null = null
export const runIngestExclusive = (deps: IngestDeps, opts: IngestOpts = {}) =>
  (running ??= runIngest(deps, opts).finally(() => (running = null)))

/**
 * IGDB ids of the bundled index's games that have no PS5 date and no PS4 date (`d` and `b` both unset: IGDB lists PS5 for them
 * with the date TBD, or lists no day at all). Such a game is not out on PS5 and does not play on it through backward compatibility,
 * so no PS5 row may be assumed for it from a PC post (bug-107). Fails open: undefined when the index cannot be read, and then
 * nothing is dropped or held back.
 */
const ps5DatelessCache = new Map<string, Set<number>>()
export const ps5DatelessFromIndex = (url: URL = new URL('../../../ios/Playscribe/Resources/Data/ps5-index.json', import.meta.url)) => {
  const cached = ps5DatelessCache.get(url.href)
  if (cached) return cached
  try {
    const raw = JSON.parse(readFileSync(url, 'utf8'))
    const ids = new Set<number>()
    for (const g of raw.games ?? raw) if (typeof g.i === 'number' && !g.d && !g.b) ids.add(g.i)
    ps5DatelessCache.set(url.href, ids)
    return ids
  } catch {
    return undefined
  }
}

/**
 * IGDB id to PS4 release day, from the bundled PS5 index (`b`: set only when the game had a PS4 release before its PS5 one).
 * Fails closed: undefined when the index cannot be read, and the passes that need it then do nothing (an empty map would
 * read as "no game had a PS4 release" and drop real rows).
 */
const ps4SinceCache = new Map<string, Map<number, string>>()
export const ps4SinceFromIndex = (url: URL = new URL('../../../ios/Playscribe/Resources/Data/ps5-index.json', import.meta.url)) => {
  const cached = ps4SinceCache.get(url.href)
  if (cached) return cached
  try {
    const raw = JSON.parse(readFileSync(url, 'utf8'))
    const map = new Map<number, string>()
    for (const g of raw.games ?? raw) if (typeof g.i === 'number' && typeof g.b === 'string') map.set(g.i, g.b)
    if (!map.size) return undefined
    ps4SinceCache.set(url.href, map)
    return map
  } catch {
    return undefined
  }
}
