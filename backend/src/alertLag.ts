// core-ps5-alert-lag (why.md, "lag measured on alerts"): how many hours after a PS5 update went live its notes first reached the
// feed. Measured once per update, in the run that first claims its live PS5 row for an alert (queueNewPs5 / pushNewPs5), against
// the PS5 row's own live time. Library games (any device follows the game, counts only) are reported first.
import type { DB } from './db.ts'

export interface LagRow { releaseId: string; gameId: string; hours: number; library: boolean }

/** One row per release claimed this run that has a PS5 live time. `at` is when the run claimed them. */
export const alertLags = (db: DB, releaseIds: string[], at = new Date()): LagRow[] => {
  const live = db.prepare("SELECT p.live_at, r.game_id FROM platform_releases p JOIN releases r ON r.id = p.release_id WHERE p.release_id = ? AND p.platform = 'ps5'")
  const followed = db.prepare('SELECT 1 FROM follows WHERE game_id = ? LIMIT 1')
  const rows: LagRow[] = []
  for (const releaseId of new Set(releaseIds)) {
    const r = live.get(releaseId) as { live_at: string | null; game_id: string } | undefined
    if (!r?.live_at) continue
    let value: unknown
    try { value = (JSON.parse(r.live_at) as { value?: unknown }).value } catch { continue }
    const t = typeof value === 'string' ? Date.parse(value) : NaN
    if (!Number.isFinite(t)) continue
    rows.push({ releaseId, gameId: r.game_id, hours: Math.max(0, (at.getTime() - t) / 3_600_000), library: !!followed.get(r.game_id) })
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
export const lagSummary = (rows: LagRow[], maxAgeHours: number): string | null => {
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
    line('Library games', fresh.filter((r) => r.library)),
    line('All games', fresh),
    late ? `- ${late} first seen more than ${maxAgeHours} h after going live (added late or backfilled), not counted` : '',
  ].filter((l) => l !== '').join('\n') + '\n'
}
