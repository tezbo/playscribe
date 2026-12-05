// Launch gaps (bug-101): a top-300 game more than 14 days past its PS5 launch with no update at all must have a written reason,
// so a big release can't sit on "No updates yet" unnoticed (Call of Duty: Modern Warfare 4, six weeks). A reason is one of:
//   - the feed marks the game patchSource false (registry sourceGap, or only manual PS5 sources: the app says it doesn't track it);
//   - an entry in launch-gap-notes.json ({ igdbId, name, reason, next, checked }), rechecked every 30 days.
// Usage: npx tsx scripts/launch-gaps.ts <feed dir> [--days 14] [--fail]. An error annotation per game without a reason; exits 1 only with --fail.
import { readFileSync } from 'node:fs'
import { ps5Coverage } from './ps5-coverage.ts'

const read = (p: string) => JSON.parse(readFileSync(p, 'utf8'))
const here = (rel: string) => new URL(rel, import.meta.url).pathname

export type LaunchGap = { rank: number; name: string; igdbId: number; launched: string; days: number; reason: 'patchSource false' | 'note' | 'note expired' | null }

export const launchGaps = (dir: string, opts: { days?: number; today?: string; notes?: { igdbId: number; checked: string }[] } = {}): LaunchGap[] => {
  const today = opts.today ?? new Date().toISOString().slice(0, 10)
  const days = opts.days ?? 14
  const index = new Map((read(here('../../ios/Playscribe/Resources/Data/ps5-index.json')).games as { i: number; d?: string | null }[]).map((g) => [g.i, g.d ?? null]))
  const feed = read(`${dir}/v1/index.json`).games as { igdbId: number; patchSource?: boolean }[]
  const unread = new Set(feed.filter((g) => g.patchSource === false).map((g) => g.igdbId))
  const notes = new Map((opts.notes ?? (read(here('./launch-gap-notes.json')).games as { igdbId: number; checked: string }[])).map((n) => [n.igdbId, n]))
  const recheckBy = new Date(Date.parse(today) - 30 * 86400_000).toISOString().slice(0, 10)
  const out: LaunchGap[] = []
  for (const r of ps5Coverage(dir, 300, today).rows) {
    if (r.state !== 'no updates' && r.state !== 'no feed file') continue
    const launched = index.get(r.igdbId)
    if (!launched) continue
    const age = Math.floor((Date.parse(today) - Date.parse(launched)) / 86400_000)
    if (age <= days) continue
    const note = notes.get(r.igdbId)
    const reason = unread.has(r.igdbId) ? 'patchSource false' : note ? (note.checked >= recheckBy ? 'note' : 'note expired') : null
    out.push({ rank: r.rank, name: r.name, igdbId: r.igdbId, launched, days: age, reason })
  }
  return out
}

if (process.argv[1]?.endsWith('launch-gaps.ts')) {
  const dir = process.argv[2]
  if (!dir) throw new Error('usage: launch-gaps.ts <feed dir> [--days 14] [--fail]')
  const days = process.argv.includes('--days') ? Number(process.argv[process.argv.indexOf('--days') + 1]) : 14
  const gaps = launchGaps(dir, { days })
  const open = gaps.filter((g) => g.reason === null || g.reason === 'note expired')
  console.log(`Launch gaps: ${gaps.length} top-300 games more than ${days} days past PS5 launch with no update; ${open.length} without a current reason`)
  for (const g of gaps) console.log(`  #${g.rank} ${g.name} (${g.igdbId}), launched ${g.launched}, ${g.days} days: ${g.reason ?? 'NO REASON'}`)
  for (const g of open) console.log(`::error title=Launch gap: ${g.name}::#${g.rank}, ${g.days} days past PS5 launch with no update and ${g.reason === 'note expired' ? 'a reason older than 30 days' : 'no reason'}. Find a source, or add a reason to backend/scripts/launch-gap-notes.json (bug-101).`)
  if (process.argv.includes('--fail') && open.length) process.exit(1)
}
