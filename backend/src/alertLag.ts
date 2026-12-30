// core-ps5-alert-lag (why.md, "lag measured on alerts"): how many hours after a PS5 update went live its notes first reached the
// feed. Measured once per update, in the run that first claims its live PS5 row for an alert (queueNewPs5 / pushNewPs5), against
// the PS5 row's own live time. Library games (any device follows the game, counts only) are reported first.
import { readFileSync } from 'node:fs'
import type { DB } from './db.ts'

export interface LagRow { releaseId: string; gameId: string; hours: number; library: boolean; top300?: boolean }

let top: Set<number> | undefined
/** IGDB ids of the 300 most popular games in the app's bundled PS5 index (the coverage measure's list). */
const top300 = (): Set<number> => {
  if (top) return top
  try {
    const games = JSON.parse(readFileSync(new URL('../../ios/Playscribe/Resources/Data/ps5-index.json', import.meta.url), 'utf8')).games as { i: number }[]
    top = new Set(games.slice(0, 300).map((g) => g.i))
  } catch {
    top = new Set()
  }
  return top
}

/** One row per release claimed this run that has a PS5 live time. `at` is when the run claimed them. */
export const alertLags = (db: DB, releaseIds: string[], at = new Date()): LagRow[] => {
  const live = db.prepare("SELECT p.live_at, r.game_id FROM platform_releases p JOIN releases r ON r.id = p.release_id WHERE p.release_id = ? AND p.platform = 'ps5'")
  const followed = db.prepare('SELECT 1 FROM follows WHERE game_id = ? LIMIT 1')
  const igdbOf = db.prepare('SELECT igdb_id FROM games WHERE id = ?')
  const rows: LagRow[] = []
  for (const releaseId of new Set(releaseIds)) {
    const r = live.get(releaseId) as { live_at: string | null; game_id: string } | undefined
    if (!r?.live_at) continue
    let value: unknown
    try { value = (JSON.parse(r.live_at) as { value?: unknown }).value } catch { continue }
    const t = typeof value === 'string' ? Date.parse(value) : NaN
    if (!Number.isFinite(t)) continue
    const igdb = (igdbOf.get(r.game_id) as { igdb_id: number | null } | undefined)?.igdb_id
    rows.push({ releaseId, gameId: r.game_id, hours: Math.max(0, (at.getTime() - t) / 3_600_000), library: !!followed.get(r.game_id), top300: igdb != null && top300().has(igdb) })
  }
  return rows
}

export const median = (xs: number[]) => {
  if (!xs.length) return null
  const s = [...xs].sort((a, b) => a - b)
  const m = Math.floor(s.length / 2)
  return s.length % 2 ? s[m]! : (s[m - 1]! + s[m]!) / 2
}

const h = (x: number) => `${x < 10 ? x.toFixed(1) : Math.round(x)} h`

/** The run summary section. Updates first seen more than `maxAgeHours` after going live (a game added late, a backfill) are
 * counted apart, so they do not pass for lag. Null when nothing new went live this run. */
export const lagSummary = (rows: LagRow[], maxAgeHours: number, isPublic = false): string | null => {
  if (!rows.length) return null
  const fresh = rows.filter((r) => r.hours <= maxAgeHours)
  const late = rows.length - fresh.length
  const line = (label: string, xs: LagRow[]) => {
    if (!xs.length) return `- ${label}: none this run`
    const worst = xs.reduce((a, b) => (b.hours > a.hours ? b : a))
    return `- ${label}: ${xs.length} update${xs.length === 1 ? '' : 's'}, median ${h(median(xs.map((x) => x.hours))!)}, worst ${h(worst.hours)} (${worst.releaseId})`
  }
  return [
    '## PS5 alert lag',
    '',
    'Hours from an update going live on PS5 to its notes first reaching the feed.',
    '',
    isPublic ? '' : line('Library games', fresh.filter((r) => r.library)),
    line('All games', fresh),
    late ? `- ${late} first seen more than ${maxAgeHours} h after going live (added late or backfilled), not counted` : '',
  ].filter((l) => l !== '').join('\n') + '\n'
}

/**
 * s-notes-alert-lag-headline: keep each update's notes lag, measured once, the first run the update is claimed for an alert with PS5
 * notes (a release that alerted before its notes is measured when they arrive). Updates first seen after `maxAgeHours` are not kept:
 * they were added late or backfilled, so they would pass for lag.
 */
export const recordLags = (db: DB, rows: LagRow[], maxAgeHours: number, at = new Date()) => {
  const hasNotes = db.prepare('SELECT notes FROM releases WHERE id = ?')
  const ins = db.prepare('INSERT OR IGNORE INTO alert_lags (release_id, game_id, hours, library, top300, measured_at) VALUES (?, ?, ?, ?, ?, ?)')
  let kept = 0
  for (const r of rows) {
    if (r.hours > maxAgeHours) continue
    const notes = JSON.parse((hasNotes.get(r.releaseId) as { notes: string } | undefined)?.notes ?? '[]') as { items: { pcOnly?: boolean }[] }[]
    if (!notes.some((s) => s.items.some((i) => !i.pcOnly))) continue
    kept += Number(ins.run(r.releaseId, r.gameId, r.hours, r.library ? 1 : 0, r.top300 ? 1 : 0, at.toISOString()).changes)
  }
  return kept
}

export const percentile = (xs: number[], p: number) => {
  if (!xs.length) return null
  const s = [...xs].sort((a, b) => a - b)
  return s[Math.min(s.length - 1, Math.ceil((p / 100) * s.length) - 1)]!
}

/** What may leave the run (t-081): the state file, the job log and the run summary are public, so they carry the overall groups only. */
export const publicLagStats = (stats: LagStats[]) => stats.filter((s) => s.group !== 'library')

/** Anything in a published lag file beyond the overall groups; the publish step refuses to go on when there is some. */
export const lagFileProblems = (file: { groups?: { group?: unknown }[] }): string[] =>
  (file.groups ?? []).filter((g) => g.group !== 'top300' && g.group !== 'all').map((g) => `notes-lag.json: unexpected group ${String(g.group)}`)

export interface LagStats { group: 'library' | 'top300' | 'all'; n: number; median: number | null; p90: number | null; worst: { releaseId: string; hours: number }[] }

/** Median, p90 and the worst 5 over the kept lags of the last `days` days, for library games, top-300 games and all games. */
export const lagStats = (db: DB, days = 7, at = new Date()): LagStats[] => {
  const since = new Date(at.getTime() - days * 86400e3).toISOString()
  const rows = db.prepare('SELECT release_id, hours, library, top300 FROM alert_lags WHERE measured_at >= ?').all(since) as { release_id: string; hours: number; library: number; top300: number }[]
  const of = (group: LagStats['group'], xs: typeof rows): LagStats => ({
    group,
    n: xs.length,
    median: median(xs.map((x) => x.hours)),
    p90: percentile(xs.map((x) => x.hours), 90),
    worst: [...xs].sort((a, b) => b.hours - a.hours).slice(0, 5).map((x) => ({ releaseId: x.release_id, hours: Math.round(x.hours * 10) / 10 })),
  })
  return [of('library', rows.filter((r) => r.library)), of('top300', rows.filter((r) => r.top300)), of('all', rows)]
}

/** The run summary's rolling section, and the lines for the epic card. */
export const lagStatsSummary = (stats: LagStats[], days = 7): string => {
  const label = { library: 'Library games', top300: 'Top-300 games', all: 'All games' }
  return [
    `## PS5 notes lag, last ${days} days`,
    '',
    'Hours from an update going live on PS5 to its notes first reaching the feed.',
    '',
    ...stats.map((s) => (s.n ? `- ${label[s.group]}: ${s.n} updates, median ${h(s.median!)}, p90 ${h(s.p90!)}; worst ${s.worst.map((w) => `${w.releaseId} ${h(w.hours)}`).join(', ')}` : `- ${label[s.group]}: none`)),
  ].join('\n') + '\n'
}
