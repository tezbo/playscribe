// PS5 patch coverage (Terry, 30 Nov 2026: PS5 patch coverage is the team's one top priority). The measure: of the N most popular games in
// the bundled PS5 index (released ones only), the share whose newest PS5 update is current and lists notes.
//   current     = the newest update with a live PS5 row was announced within the last 365 days
//   with notes  = that update lists at least one note line (a summary with a link is counted apart, as 'summary only', and never as covered)
// A game with evidence that no patch is expected (the publisher's own page shows its last patch) goes in scripts/ps5-coverage-allow.json
// with that reason and the date it was checked, and counts as covered. Never guess. An entry checked more than 90 days ago counts as
// 'allow expired' until someone reads the publisher's page again (Quinn, 3 Dec 2026): a game can start patching again.
// METHOD CHANGE, 7 Dec 2026 (data-top300-index-fixes, #852): games with no release date are not measured. A top-300 game whose PS5 date is TBD with no day
// and no PS4 date is not released on PS5, so it is left out of the denominator. 7 Dec on the same feed: 218 of 280 on the old method, 215 of 275 on the new (the
// covered count falls 177 to 174 because three of the five, Euro Truck Simulator 2, Supermarket Simulator and Pao Pao, had been counted through assumed PS5
// rows made from PC posts, which bug-107 removes). Compare releases like for like: old-method numbers with old-method numbers.
// Usage: npx tsx scripts/ps5-coverage.ts <feed dir holding v1/> [--top 300] [--list] [--floor 60] [--strip 18]
//   --floor P  exits 1 when the share is under P percent;  --strip N  exits 1 when any of the first N games (the Popular strip) is not covered.
import { readFileSync } from 'node:fs'

const read = (p: string) => JSON.parse(readFileSync(p, 'utf8'))
const here = (rel: string) => new URL(rel, import.meta.url).pathname
const key = (n: string) => n.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/\b(the|a|an)\b/g, '').replace(/[^a-z0-9]+/g, '')

export type CoverageState = 'covered' | 'allowed' | 'allow expired' | 'no feed file' | 'no updates' | 'PC-only' | 'stale PS5' | 'current, no notes' | 'summary only'

export const ps5Coverage = (dir: string, top = 300, today = new Date().toISOString().slice(0, 10)) => {
  const cutoff = new Date(Date.parse(today) - 365 * 86400_000).toISOString().slice(0, 10)
  // The measured set is pinned (ps5-coverage-top300.json): the first 300 of the index as it stood before the 15 Dec 2026 rebuild. A rebuild re-ranks the
  // index by popularity, and that alone moved the number from 223 of 276 to 173 of 251. A game the index no longer holds is not measured.
  const all = read(here('../../ios/Playscribe/Resources/Data/ps5-index.json')).games as { i: number; n: string; d?: string | null; b?: string | null; q?: string }[]
  const byId = new Map(all.map((g) => [g.i, g]))
  const index = (read(here('ps5-coverage-top300.json')).ids as number[]).map((id) => byId.get(id)).filter((g): g is (typeof all)[number] => !!g).slice(0, top)
  const allow = new Map((read(here('./ps5-coverage-allow.json')) as { igdbId: number; reason: string; checked: string }[]).map((a) => [a.igdbId, a]))
  const recheckBy = new Date(Date.parse(today) - 90 * 86400_000).toISOString().slice(0, 10)
  const feed = read(`${dir}/v1/index.json`).games as { id: string; igdbId: number; name: string; notesLink?: string }[]
  const byIgdb = new Map(feed.map((g) => [g.igdbId, g]))
  const byName = new Map(feed.map((g) => [key(g.name), g]))
  const rows: { rank: number; name: string; igdbId: number; state: CoverageState; linked: boolean }[] = []
  index.forEach((g, n) => {
    if (g.d && g.d > today) return
    // A game IGDB has no PS5 date for (precision TBD, no day: Euro Truck Simulator 2, Phantom Blade: Executioners, Rideshare "Stimulator") is not out on PS5, so it is not a gap (data-top300-index-fixes, 7 Dec 2026).
    if (!g.d && !g.b && g.q === 'tbd') return
    const f = byIgdb.get(g.i) ?? byName.get(key(g.n))
    let state: CoverageState
    if (!f) state = 'no feed file'
    else {
      const rs = (read(`${dir}/v1/games/${f.id}.json`).releases ?? []) as { announcedAt: string; platforms: { platform: string; status?: string }[]; notes?: { items: unknown[] }[]; notesKind?: string }[]
      // Only a PS5 row that is live counts: an announced or not-planned one is not an update players can have. Newest first, sorted here rather than trusted.
      const ps5 = rs.filter((r) => r.platforms.some((p) => p.platform === 'ps5' && p.status === 'live')).sort((a, b) => b.announcedAt.localeCompare(a.announcedAt))
      if (!rs.length) state = 'no updates'
      else if (!ps5.length) state = 'PC-only'
      else if (ps5[0]!.announcedAt.slice(0, 10) < cutoff) state = 'stale PS5'
      else state = (ps5[0]!.notes ?? []).some((s) => s.items.length) ? 'covered' : ps5[0]!.notesKind === 'summary' ? 'summary only' : 'current, no notes'
    }
    const allowed = allow.get(g.i)
    if (state !== 'covered' && allowed) state = allowed.checked >= recheckBy ? 'allowed' : 'allow expired'
    rows.push({ rank: n + 1, name: g.n, igdbId: g.i, state, linked: !!f?.notesLink })
  })
  const ok = rows.filter((r) => r.state === 'covered' || r.state === 'allowed').length
  return { rows, measured: rows.length, ok, pct: rows.length ? (100 * ok) / rows.length : 100 }
}

if (process.argv[1]?.endsWith('ps5-coverage.ts')) {
  const arg = (f: string) => (process.argv.includes(f) ? Number(process.argv[process.argv.indexOf(f) + 1]) : undefined)
  const dir = process.argv[2]
  if (!dir) throw new Error('usage: ps5-coverage.ts <feed dir> [--top N] [--list] [--floor P] [--strip N] [--require-feed-file]')
  const { rows, measured, ok, pct } = ps5Coverage(dir, arg('--top') ?? 300)
  const counts = new Map<string, number>()
  for (const r of rows) counts.set(r.state, (counts.get(r.state) ?? 0) + 1)
  console.log(`PS5 coverage: ${ok} of ${measured} released games in the top ${arg('--top') ?? 300} show a current PS5 update with notes (${pct.toFixed(1)}%)`)
  // Three groups for Terry (s-notes-barred-games-link-the-notes): notes in the app, a link to the studio's own page only, nothing. A link never counts as covered.
  const inApp = rows.filter((r) => r.state === 'covered' || r.state === 'allowed').length
  const linkedOnly = rows.filter((r) => r.state !== 'covered' && r.state !== 'allowed' && r.linked).length
  console.log(`  groups: notes in app ${inApp}, linked only ${linkedOnly}, nothing ${measured - inApp - linkedOnly}`)
  for (const [s, n] of [...counts].sort((a, b) => b[1] - a[1])) console.log(`  ${s}: ${n}`)
  if (process.argv.includes('--list')) for (const r of rows) if (r.state !== 'covered' && r.state !== 'allowed') console.log(`  #${r.rank} ${r.name} (${r.igdbId}): ${r.state}${r.linked ? ' (linked)' : ''}`)
  const strip = arg('--strip')
  const bad = strip ? rows.filter((r) => r.rank <= strip && r.state !== 'covered' && r.state !== 'allowed') : []
  for (const r of bad) console.log(`::error title=Popular game without a current PS5 update::${r.name}: ${r.state}`)
  // bug-170: a popular-list game with no feed file at all has nowhere to show even an honest line; fail the run with the names.
  // Named exceptions, each with why: a game with no official page we can link has no honest way onto a game page yet.
  const KNOWN_NO_FILE: Record<number, string> = { 218551: 'Pizza Fun: IGDB has no website and no official page was found (18 Dec 2026)' }
  const noFile = process.argv.includes('--require-feed-file') ? rows.filter((r) => r.state === 'no feed file' && !KNOWN_NO_FILE[r.igdbId]) : []
  for (const r of rows) if (r.state === 'no feed file' && KNOWN_NO_FILE[r.igdbId]) console.log(`::warning title=Popular game with no feed file (known)::${KNOWN_NO_FILE[r.igdbId]}`)
  for (const r of noFile) console.log(`::error title=Popular game with no feed file::${r.name} (${r.igdbId})`)
  const floor = arg('--floor')
  if (floor !== undefined && pct < floor) console.log(`::error title=PS5 coverage below the floor::${pct.toFixed(1)}% is under ${floor}%`)
  if ((floor !== undefined && pct < floor) || bad.length || noFile.length) process.exit(1)
}
