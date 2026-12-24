// Checks every World file in src/sources/world/ against a feed snapshot: shape, plot words, and that each entry's source is real
// (a database entry quotes the game's IGDB summary; an official entry's https host is one of the game's own registry source hosts).
// Usage: npx tsx scripts/world-check.ts <feed dir holding v1/>   (exits 1 when any entry fails)
import { readFileSync } from 'node:fs'
import { registry } from '../src/registry.ts'
import { checkWorld, loadWorldFiles } from '../src/world.ts'

const dir = process.argv[2]
if (!dir) { console.error('usage: world-check.ts <feed dir holding v1/>'); process.exit(2) }
let failed = 0
const files = loadWorldFiles()
for (const file of files) {
  const g = registry.games[file.game]
  if (!g?.igdbId) { console.log(`${file.game}: not a registry game with an igdbId`); failed++; continue }
  let summary: string | undefined
  try { summary = JSON.parse(readFileSync(`${dir}/v1/info/${g.igdbId % 100}.json`, 'utf8')).games?.[g.igdbId]?.summary } catch { console.log(`${file.game}: no info shard in the snapshot`); failed++; continue }
  const hosts = g.sources.flatMap((s) => { try { return [new URL(s.url).hostname] } catch { return [] } })
  const problems = checkWorld(file, summary, hosts)
  for (const p of problems) console.log(p)
  failed += problems.length
  console.log(`${file.game}: ${file.entries.length} entries (${file.entries.filter((e) => e.verification === 'official').length} official, ${file.entries.filter((e) => e.verification === 'database').length} database)`)
}
console.log(`world-check: ${files.length} games, ${failed} problems`)
process.exit(failed ? 1 : 0)
