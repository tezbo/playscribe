import { dropFaultyTimes } from './igdbBasics.ts'
import { contentLaunchesOf, gameNamesOf, type GameNames } from './launches.ts'
import { mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import type { DB } from './db.ts'
import type { Release } from './types.ts'
import { issuesOf } from './issues.ts'
import { loadPlus } from './plus.ts'
import { storedPlusMonths, withPlusCovers } from './plusAuto.ts'
import { sourcesFor } from './ingest/pipeline.ts'
import { loadTipFile, tipsToPublish } from './tips.ts'
import { registry } from './registry.ts'
import { isPopular } from './popular.ts'
import { rankNews } from './newsRank.ts'
import { loadSeries, seriesStoriesFor } from './series.ts'
import { gameFromRow, getRelease, listReleases, newsOf, releaseFromRow, sourceChecks } from './store.ts'

// Writes the read side of the API as static files, so the app can sync from any static host
// (the `feed` branch on GitHub, see .github/workflows/feed.yml). Shapes match docs/api.md.
//   v1/index.json          every game, with its newest release and when it last changed
//   v1/games/<id>.json     one game, all its releases, its known issues and its showing Companion tips
//   v1/news/<id>.json      one game's news headlines (title, date, url), newest first
//   v1/latest.json         the 100 most recently changed releases, for a cheap "anything new?" check
//   v1/review.json         open review items (public post links only)
//   v1/plus.json           the hand-curated PS Plus monthly games (src/sources/plus.json)
// Output is deterministic for the same data, so an unchanged run produces no commit.
// The app re-reads a game's history only when its index entry's updatedAt moves. A change to how every release is written (27 Nov 2026, floor raised 29 Nov to the merge: a headline and
// key changes added to each) moves nothing in the data, so every entry is floored at the moment of the change: each device re-reads its library games once.
// A later real update is newer than the floor and wins. Raise it again for the next change of shape, to a time already past when the change publishes: a floor in the future would hide a real update that lands before it.
// 7 Dec 2026 (s-07-tips-app-wire): games/<id>.json gained `tips`, published from the first Feed run after #877; raised so every device
// re-reads its library games once and caches the tips the app now shows.
// 24 Dec 2026 (bug-215): every release's headline and note lines change (count line for a post with no subtitle, list marks stripped), so every device re-reads each game once.
// 30 Dec 2026 AEDT (bug-266): raised for three read-time changes that should each have raised it: line types (mf-04), source headings as
// groups (bug-262) and announcement first lines (bug-263, corrected by bug-266). It also covers contentLaunches (mf-01). Without it an app left open keeps the old lines until it is relaunched.
// 30 Dec 2026 AEDT (bug-268): raised again, a picture address no longer comes out as a PS5 update page link.
// 31 Dec 2026 AEDT (bug-297): raised so an open app drops a content launch that belonged to another game of the series.
// 1 Jan 2027 AEDT (bug-298): raised, a line that opens with a plain fix word counts as a fix under any heading, so counts, headlines and key changes move.
// 1 Jan 2027 AEDT (bug-302): raised so an open app drops the Follow button from known-issue lines that say they are fixed and from goodbyes. Raised twice, the second time for "… has been fixed".
// 1 Jan 2027 AEDT (bug-308): raised so an open app drops PS5 rows assumed for a game dated only to a year.
// 2 Jan 2027 AEDT (bug-313): raised, notes to the player and download sizes are no longer counted as changes, and a tuning figure is a balance change.
// 2 Jan 2027 AEDT (bug-303): raised so an open app re-reads known issues: fixed ones, headings, and ones a mere name had marked as fixed.
// 2 Jan 2027 AEDT (bug-326): raised so an open app drops greetings, goodbyes and thank-yous that were counted as changes.
// 2 Jan 2027 AEDT (bug-328): raised, a fix or a technical line that opens with a tuning verb is no longer a balance change.
// 2 Jan 2027 AEDT (bug-331): raised so an open app hides the lines a studio's own spoiler warning covers.
// 2 Jan 2027 AEDT (bug-322): raised, adverts and link rows leave the known issues, and two lines typed wrongly by bug-328 are put right.
// 2 Jan 2027 AEDT (bug-329): raised so an open app drops divider lines that were counted as changes.
// 2 Jan 2027 AEDT (bug-333): raised so an open app hides the lists a studio folded away to prevent spoilers.
// 2 Jan 2027 AEDT (bug-332, step 1): raised so an open app drops link lines and stops counting dates and version numbers.
export const SHAPE_STAMP = '2027-01-01T19:35:00.000Z'
/** Names of every game in the database, so a sibling's launch is known for what it is (bug-297). */
const knownNames = (db: DB) => gameNamesOf((db.prepare('SELECT name FROM games').all() as { name: string }[]).map((r) => r.name))
const write = (path: string, data: unknown) => writeFileSync(path, JSON.stringify(data, null, 1) + '\n')

/**
 * One game's files and its index entry (null when the game is not published: retired, or derived with no release yet).
 * Auto-onboarded games (0.5.4) are published once they have a release; until then the feed branch and the app's
 * index stay as small as the hand registry. Their news headlines are not kept (pipeline).
 */
/**
 * Honest-miss state 3 ("Couldn't check for new PS5 updates since …"): while the latest read of any of the game's own polled
 * sources failed, the time all of them were last read (the oldest of their last good reads; null if one was never read).
 * Absent while every source's latest read worked, so a quiet run still writes the same files. Shared press feeds don't count,
 * and a game with no polled source never carries it.
 */
export const sourceCheckOf = (db: DB, gameId: string): { lastSuccessfulCheck: string | null } | null => {
  const row = db.prepare('SELECT * FROM games WHERE id = ?').get(gameId) as Record<string, any> | undefined
  const ids = row ? sourcesFor(row).filter((s) => s.fetch === 'auto').map((s) => s.id) : []
  if (!ids.length) return null
  const states = db.prepare(`SELECT last_status, last_ok_at FROM source_state WHERE source_id IN (${ids.map(() => '?').join(',')})`).all(...ids) as { last_status: number | null; last_ok_at: string | null }[]
  if (!states.some((s) => s.last_status !== 200)) return null
  const ok = states.map((s) => s.last_ok_at)
  return { lastSuccessfulCheck: states.length === ids.length && ok.every((t): t is string => !!t) ? (ok as string[]).reduce((m, t) => (t < m ? t : m)) : null }
}

/**
 * True when nothing the feed reads can bring this registry game a PS5 patch, so the index marks it `patchSource: false` and the
 * app says it doesn't track the game's updates, never "No updates yet" (copy-untracked-no-updates-yet). Two cases: no source at
 * all (`sourceGap`), or every source that carries PS5 patches is `fetch: manual` and nothing was ever served (bug-101: the Call of
 * Duty patch pages refuse our reader, so Modern Warfare 4 read "No updates yet" six weeks after launch). A served release wins.
 */
export const hasNoReadablePatchSource = (gameId: string, releaseCount: number): boolean => {
  const sources = registry.games[gameId]?.sources
  if (!sources) return false
  if (sources.length === 0) return true
  const ps5 = sources.filter((s) => s.platforms.includes('ps5'))
  return releaseCount === 0 && ps5.length > 0 && ps5.every((s) => s.fetch === 'manual')
}

/**
 * bug-169: true while the registry says no allowed source carries this game's notes (`notesGap`) AND its newest live PS5 update has
 * none. The app then says Playscribe can't read this game's patch notes, never "No patch notes found yet… we keep looking", which
 * promises what we know won't come. Once notes do arrive for the newest update the key goes by itself, so a fixed gap can't stay claimed.
 */
export const notesUnreadable = (gameId: string, releases: Release[]): boolean => {
  if (!registry.games[gameId]?.notesGap) return false
  const newest = releases.find((r) => !r.ps4 && r.platforms.some((p) => p.platform === 'ps5' && p.status === 'live'))
  return !!newest && !newest.notes.some((s) => s.items.length > 0)
}

/**
 * s-notes-barred-games-link-the-notes: the studio's own notes page (registry `notesLink`) while the game's newest live PS5 update has no
 * notes, or the game has no live PS5 update at all. Absent once notes arrive, so a link never sits beside notes we can read.
 */
const ps5Unreadable = new Set((JSON.parse(readFileSync(new URL('./sources/ps5-unreadable.json', import.meta.url), 'utf8')) as { games: string[] }).games)

/** bug-221: a listed game with no live PS5 row. The app reads it as "can't get PS5 updates" though PC rows are served. */
export const isPs5Unreadable = (gameId: string, releases: Release[]): boolean =>
  ps5Unreadable.has(gameId) && !releases.some((r) => r.platforms.some((p) => p.platform === 'ps5' && p.status === 'live'))

const looseLinks = JSON.parse(readFileSync(new URL('./sources/notes-links.json', import.meta.url), 'utf8')) as Record<string, string>

export const notesLinkOf = (gameId: string, releases: Release[]): string | undefined => {
  const url = registry.games[gameId]?.notesLink ?? looseLinks[gameId]
  if (!url || !url.startsWith('https://')) return undefined
  const newest = releases.find((r) => !r.ps4 && r.platforms.some((p) => p.platform === 'ps5' && p.status === 'live'))
  return newest && newest.notes.some((s) => s.items.length > 0) ? undefined : url
}

/** bug-212: a PS Plus lineup game IGDB knows (plus_covers keeps its id) always has a file, even before its first release, so the lineup card opens a real page. */
const isPlusLineup = (db: DB, igdbId: number | null | undefined) =>
  !!igdbId && !!db.prepare('SELECT 1 FROM plus_covers WHERE igdb_id = ?').get(igdbId)

const writeGame = (db: DB, root: string, g: ReturnType<typeof gameFromRow>, autoIds: Set<string>, retired: Set<string>, known: GameNames, seriesOf?: ReturnType<typeof seriesStoriesFor>) => {
  const releases = listReleases(db, [g.id], { limit: 1000 })
  // bug-170: an auto-onboarded game with no release yet stays unpublished, except a popular-list game, which always has a file
  // (the app then shows its honest line and any link, never nothing).
  if (retired.has(g.id) || (autoIds.has(g.id) && releases.length === 0 && !isPopular(g.igdbId) && !isPlusLineup(db, g.igdbId))) return null
  const updatedAt = releases.reduce((m, r) => (r.updatedAt > m ? r.updatedAt : m), '')
  // A registry game with no patch source (registry `sourceGap`) is listed for its basics, but nothing fetches its patches: the
  // app must say it doesn't track its updates, not "No updates yet" (copy-untracked-no-updates-yet). Only that case carries the key.
  // data-persona-games-sweep-08: an auto-onboarded game with no Steam page has no source at all (sourcesFor gives it none), so nothing is read
  // for it. Eight top-300 games (Stumble Guys, eFootball, FIFA 22, KH III…) read "No PS5 updates found yet", which says we looked.
  const unsourcedAuto = autoIds.has(g.id) && !registry.games[g.id] && releases.length === 0 && !(db.prepare('SELECT steam_app_id AS s FROM games WHERE id = ?').get(g.id) as { s: number | null } | undefined)?.s
  const noSource = hasNoReadablePatchSource(g.id, releases.length) || unsourcedAuto
  // News headlines are kept for hand-registered games and for popular-list games (bug-195: 208 of the top 300 had no News section); thousands of other news files would swell the feed branch.
  if (!autoIds.has(g.id) || isPopular(g.igdbId) || isPlusLineup(db, g.igdbId)) {
    const items = rankNews(newsOf(db, g.id, 40), 3, g.name).slice(0, 20)
    // newestAt: the date of the newest story in `items` (ranking can put real news above a newer deal, so items[0] is not always it), so the app can say how long the game has been quiet. Absent when there are no stories.
    const newestAt = items.reduce((m, n) => (n.date > m ? n.date : m), '')
    const series = seriesOf?.(g.id)
    write(join(root, 'news', `${g.id}.json`), { items, ...(newestAt ? { newestAt } : {}), ...(series ? { series } : {}) })
  }
  const check = sourceCheckOf(db, g.id)
  // Companion tips (s-07-tips-app-wire): only those whose release's live PS5 row is official or reported; absent when none, so a game
  // without tips writes the same file as before.
  const tips = tipsToPublish(loadTipFile(g.id), releases)
  const contentLaunches = contentLaunchesOf(g.id, g.name, newsOf(db, g.id, 200), new Date().toISOString().slice(0, 10), known)
  write(join(root, 'games', `${g.id}.json`), { game: g, releases, issues: issuesOf(g.id, releases), ...(tips.length ? { tips } : {}), ...(contentLaunches.length ? { contentLaunches } : {}), ...(check ?? {}) })
  // `changed` is the real newest data change (it feeds the feed's own updatedAt); the entry's updatedAt carries the floor.
  return { entry: { ...g, latestReleaseId: releases[0]?.id ?? null, releaseCount: releases.length, updatedAt: updatedAt ? (updatedAt > SHAPE_STAMP ? updatedAt : SHAPE_STAMP) : null, ...(noSource ? { patchSource: false } : {}), ...(isPs5Unreadable(g.id, releases) ? { ps5Unreadable: true } : {}), ...(isPlusLineup(db, g.igdbId) ? { plusLineup: true } : {}), ...(notesUnreadable(g.id, releases) ? { notesReadable: false } : {}), ...(notesLinkOf(g.id, releases) ? { notesLink: notesLinkOf(g.id, releases) } : {}), ...(check ?? {}) }, changed: updatedAt }
}

/**
 * A one-game check (relay "source on add"): rewrites only that game's files, its index entry, latest.json and source-checks.json
 * on top of the feed already in `outDir`. Returns false when there is no index to build on, and the caller exports everything.
 */
export const exportOneGame = (db: DB, outDir: string, gameId: string | null): boolean => {
  const root = join(outDir, 'v1')
  dropFaultyTimes(root)
  let current: { version: number; updatedAt: string | null; games: Record<string, any>[] }
  try { current = JSON.parse(readFileSync(join(root, 'index.json'), 'utf8')) } catch { return false }
  const row = gameId ? (db.prepare('SELECT * FROM games WHERE id = ?').get(gameId) as Record<string, any> | undefined) : undefined
  if (!gameId || !row) {
    // No game row (no source found, or IGDB does not know it): only the record of the check changes.
    write(join(root, 'source-checks.json'), { version: 1, checks: sourceChecks(db) })
    return !gameId
  }
  mkdirSync(join(root, 'news'), { recursive: true })
  mkdirSync(join(root, 'games'), { recursive: true })
  const autoIds = new Set((db.prepare('SELECT id FROM games WHERE auto = 1').all() as { id: string }[]).map((r) => r.id))
  const retired = new Set((db.prepare('SELECT id FROM games WHERE auto = 2').all() as { id: string }[]).map((r) => r.id))
  const written = writeGame(db, root, gameFromRow(row), autoIds, retired, knownNames(db))
  const entry = written?.entry
  const games = current.games.filter((g) => g.id !== gameId)
  if (entry) games.push(entry)
  games.sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0))
  const newest = [current.updatedAt ?? '', written?.changed ?? ''].reduce((m, x) => (x > m ? x : m), '')
  write(join(root, 'index.json'), { version: 1, updatedAt: newest || null, games })
  const latest = (db.prepare('SELECT * FROM releases ORDER BY updated_at DESC, id LIMIT 100').all() as Record<string, any>[]).map((r) => releaseFromRow(db, r))
  write(join(root, 'latest.json'), { updatedAt: newest || '1970-01-01T00:00:00.000Z', releases: latest })
  write(join(root, 'source-checks.json'), { version: 1, checks: sourceChecks(db) })
  return true
}

export const exportStatic = (db: DB, outDir: string) => {
  const root = join(outDir, 'v1')
  dropFaultyTimes(root)
  rmSync(join(root, 'games'), { recursive: true, force: true })
  rmSync(join(root, 'news'), { recursive: true, force: true })
  mkdirSync(join(root, 'news'), { recursive: true })
  mkdirSync(join(root, 'games'), { recursive: true })

  const games = (db.prepare('SELECT * FROM games ORDER BY id').all() as Record<string, any>[]).map(gameFromRow)
  const index = []
  let newest = ''
  const autoIds = new Set((db.prepare('SELECT id FROM games WHERE auto = 1').all() as { id: string }[]).map((r) => r.id))
  const retired = new Set((db.prepare('SELECT id FROM games WHERE auto = 2').all() as { id: string }[]).map((r) => r.id))
  const seriesOf = seriesStoriesFor(db, loadSeries(root))
  const known = gameNamesOf(games.map((g) => g.name))
  for (const g of games) {
    const w = writeGame(db, root, g, autoIds, retired, known, seriesOf)
    if (!w) continue
    if (w.changed && w.changed > newest) newest = w.changed
    index.push(w.entry)
  }
  const latest = (db.prepare('SELECT * FROM releases ORDER BY updated_at DESC, id LIMIT 100').all() as Record<string, any>[]).map((r) => releaseFromRow(db, r))
  const review = (db.prepare('SELECT * FROM review_items WHERE resolved_at IS NULL ORDER BY created_at, id').all() as Record<string, any>[]).map((i) => ({
    id: i.id,
    gameId: i.game_id,
    platform: i.platform,
    reason: i.reason,
    sourceId: i.source_id,
    url: i.url,
    title: i.title,
    createdAt: i.created_at,
    releaseId: i.release_id,
    release: i.release_id ? getRelease(db, i.release_id) : null,
  }))
  // "updatedAt" is the newest data change, not the run time, so quiet runs leave files untouched.
  write(join(root, 'index.json'), { version: 1, updatedAt: newest || null, games: index })
  // latest.json's updatedAt must always be a date: the 0.2.0 app (Latest.updatedAt: Date) cannot decode null from an empty feed.
  // What the Feed found when a game was added in the app (docs/api.md): the app reads this for a game with no page yet. Ids and times only.
  write(join(root, 'source-checks.json'), { version: 1, checks: sourceChecks(db) })
  write(join(root, 'latest.json'), { updatedAt: newest || '1970-01-01T00:00:00.000Z', releases: latest })
  write(join(root, 'review.json'), { items: review })
  // Manual months override the automatic ones, month by month.
  const manual = loadPlus(undefined, new Set(games.map((g) => g.id)))
  const months = new Map([...storedPlusMonths(db), ...manual.months].map((m) => [m.month, m]))
  write(join(root, 'plus.json'), { version: 1, months: withPlusCovers(db, [...months.values()]).sort((a, b) => (a.month < b.month ? 1 : -1)) })
  const published = readdirSync(join(root, 'games'))
  return { games: published.length, files: published.length * 2 + 3 }
}
