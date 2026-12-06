// Ranks the PS5-coverage gaps of the N most popular games by publisher (IGDB involved_companies, publisher = true), so one adapter can be picked
// by how many missing games it fixes. Needs TWITCH_CLIENT_ID / TWITCH_CLIENT_SECRET. Prints a table; writes nothing to the feed.
// Usage: npx tsx scripts/publisher-gaps.ts <feed dir holding v1/> [--top 1000]
import { ps5Coverage } from './ps5-coverage.ts'

const dir = process.argv[2]
const top = process.argv.includes('--top') ? Number(process.argv[process.argv.indexOf('--top') + 1]) : 1000
if (!dir) throw new Error('usage: publisher-gaps.ts <feed dir> [--top N]')
const id = process.env.TWITCH_CLIENT_ID
const secret = process.env.TWITCH_CLIENT_SECRET
if (!id || !secret) throw new Error('TWITCH_CLIENT_ID and TWITCH_CLIENT_SECRET are needed')

const tok = (await (await fetch(`https://id.twitch.tv/oauth2/token?client_id=${encodeURIComponent(id)}&client_secret=${encodeURIComponent(secret)}&grant_type=client_credentials`, { method: 'POST' })).json()) as { access_token: string }
const { rows } = ps5Coverage(dir, top)
const gaps = rows.filter((r) => r.state !== 'covered' && r.state !== 'allowed')
const pubs = new Map<number, string[]>()
for (let i = 0; i < gaps.length; i += 100) {
  const batch = gaps.slice(i, i + 100)
  const r = await fetch('https://api.igdb.com/v4/games', {
    method: 'POST',
    headers: { 'Client-ID': id, Authorization: `Bearer ${tok.access_token}`, 'Content-Type': 'text/plain' },
    body: `fields id,involved_companies.publisher,involved_companies.company.name; where id = (${batch.map((g) => g.igdbId).join(',')}); limit 100;`,
  })
  if (!r.ok) throw new Error(`IGDB ${r.status}: ${await r.text()}`)
  for (const g of (await r.json()) as { id: number; involved_companies?: { publisher?: boolean; company?: { name?: string } }[] }[])
    pubs.set(g.id, (g.involved_companies ?? []).filter((c) => c.publisher && c.company?.name).map((c) => c.company!.name!))
  await new Promise((res) => setTimeout(res, 300))
}
const by = new Map<string, { n: number; states: Map<string, number>; games: string[] }>()
for (const g of gaps) {
  for (const p of pubs.get(g.igdbId)?.length ? pubs.get(g.igdbId)! : ['(no publisher listed)']) {
    const e = by.get(p) ?? { n: 0, states: new Map<string, number>(), games: [] as string[] }
    e.n++
    e.states.set(g.state, (e.states.get(g.state) ?? 0) + 1)
    if (e.games.length < 4) e.games.push(g.name)
    by.set(p, e)
  }
}
console.log(`Top ${top}: ${gaps.length} games not covered, by publisher (a game with two publishers counts under both)`)
for (const [p, e] of [...by].sort((a, b) => b[1].n - a[1].n).slice(0, 40))
  console.log(`${String(e.n).padStart(3)}  ${p}  [${[...e.states].map(([s, n]) => `${s} ${n}`).join(', ')}]  e.g. ${e.games.join('; ')}`)
