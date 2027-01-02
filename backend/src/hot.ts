// Roadmap 11: faster alerts for a small hot set. Follows live on devices, so the server cannot know which games
// are followed; the hot set is the games that just had a patch (a follow-up hotfix is most likely there) plus a pinned list.
import { readFileSync } from 'node:fs'
import type { DB } from './db.ts'
import { isPopular } from './popular.ts'

export const HOT_WINDOW_DAYS = 14
// s-notes-faster-checks-library: followed games join the hot set, so the cap makes room for them; the run stays short (about 2 min at 12).
// bug-309: 52, the 40 from before and room for the launching games (HOT_LAUNCH_MAX), which followed games alone had crowded out.
export const HOT_MAX = 52
/** Pinned and followed games fill at most this many places before the launching games get theirs. */
export const HOT_FIRST = 40
/** r060-dayone-patch-watch: a game whose exact PS5 day is from 2 days before to 7 days after `at` is launching, so its
 *  day-one patch (ps5-patch-data.md: published within a day of the platform release) is caught at the hot cadence. */
export const LAUNCH_BEFORE_DAYS = 2
export const LAUNCH_AFTER_DAYS = 7
/** bug-309: about 30 to 60 games launch in a busy nine days, so the hot set takes this many of them and still has room for recent patches.
 *  The hourly full poll reads every launching game. */
export const HOT_LAUNCH_MAX = 12
/** A hot source may be polled again after this long; every other source keeps the hourly rule. */
export const HOT_POLL_MS = 25 * 60_000
/** s-notes-faster-checks-library: a hot game's feed-type sources (Steam news, RSS, status pages), built to be read often, may be read
 *  again after 9 minutes, so the 10-minute hot runs reach them every time. Page sources (studio and publisher pages, Ubisoft) keep HOT_POLL_MS. */
export const FAST_POLL_MS = 9 * 60_000
export const FAST_KINDS = new Set(['steamNews', 'rss', 'statuspage'])
export const hotPollMs = (kind: string) => (FAST_KINDS.has(kind) ? FAST_POLL_MS : HOT_POLL_MS)

/** Games any device follows (the relay's follow lists, loaded for the run), most followed first. */
export const followedGameIds = (db: DB): string[] =>
  (db.prepare('SELECT game_id FROM follows GROUP BY game_id ORDER BY COUNT(*) DESC, game_id').all() as { game_id: string }[]).map((r) => r.game_id)

const pinned = JSON.parse(readFileSync(new URL('./sources/hot-pinned.json', import.meta.url), 'utf8')) as { games: string[] }

const day = (at: Date, offsetDays: number) => new Date(at.getTime() + offsetDays * 86400e3).toISOString().slice(0, 10)

/** Games in their launch window (exact PS5 day only; a month, quarter, year or tbd date is not a launch), soonest first.
 *  Only games with a source to poll count: registry games, and derived games with a Steam app. */
export const launchingGameIds = (db: DB, at = new Date()): string[] =>
  (db.prepare(`SELECT id FROM games WHERE ps5_release BETWEEN ? AND ? AND COALESCE(ps5_release_precision, 'day') = 'day' AND auto <> 2
      AND (auto = 0 OR steam_app_id IS NOT NULL) ORDER BY ps5_release, id`).all(day(at, -LAUNCH_AFTER_DAYS), day(at, LAUNCH_BEFORE_DAYS)) as { id: string }[]).map((r) => r.id)

/** The launching games the hot set takes: registry and top-300 games first, then the nearest to their day. */
const hotLaunchingIds = (db: DB, at: Date): string[] => {
  const ids = launchingGameIds(db, at)
  if (ids.length <= HOT_LAUNCH_MAX) return ids
  const rank = new Map(ids.map((id) => {
    const g = db.prepare('SELECT auto, igdb_id, ps5_release FROM games WHERE id = ?').get(id) as { auto: number; igdb_id: number | null; ps5_release: string }
    return [id, (g.auto === 0 || isPopular(g.igdb_id) ? 0 : 1000) + Math.abs(Date.parse(g.ps5_release) - Date.parse(day(at, 0))) / 86400e3]
  }))
  return [...ids].sort((a, b) => rank.get(a)! - rank.get(b)!).slice(0, HOT_LAUNCH_MAX)
}

/** Pinned games first, then followed games (HOT_FIRST between them), then launching games, then the followed games left over, then the games with the newest patches in the last 14 days, up to HOT_MAX. */
export const hotGameIds = (db: DB, at = new Date(), pin: string[] = pinned.games): Set<string> => {
  const since = new Date(at.getTime() - HOT_WINDOW_DAYS * 86400e3).toISOString()
  const recent = (db.prepare('SELECT game_id FROM releases WHERE announced_at >= ? GROUP BY game_id ORDER BY MAX(announced_at) DESC').all(since) as { game_id: string }[]).map((r) => r.game_id)
  const asked = [...new Set([...pin, ...followedGameIds(db)])]
  return new Set([...new Set([...asked.slice(0, HOT_FIRST), ...hotLaunchingIds(db, at), ...asked.slice(HOT_FIRST), ...recent])].slice(0, HOT_MAX))
}
