// Checks every tips file in src/sources/tips/ against a feed snapshot, and reports per game how many tips were made and from which releases.
// Usage: npx tsx scripts/tips-check.ts <feed dir holding v1/> [--write]   (exits 1 when any tip fails; --write first refreshes each tip's ps5Row from the feed)
import { readdirSync, readFileSync } from 'node:fs'
import { writeFileSync } from 'node:fs'
import { checkTips, ps5RowOf, tipShows, type TipFile } from '../src/tips.ts'

const dir = process.argv[2]
const write = process.argv.includes('--write')
if (!dir) { console.error('usage: tips-check.ts <feed dir holding v1/>'); process.exit(2) }
const tipsDir = new URL('../src/sources/tips/', import.meta.url).pathname
let failed = 0
let total = 0
let shownTotal = 0
const rows: string[] = []
for (const f of readdirSync(tipsDir).filter((x) => x.endsWith('.json')).sort()) {
  const file = JSON.parse(readFileSync(tipsDir + f, 'utf8')) as TipFile
  let releases: { id: string; platforms?: { platform: string; status?: string; verification?: string }[] }[] = []
  try { releases = JSON.parse(readFileSync(`${dir}/v1/games/${file.game}.json`, 'utf8')).releases } catch { console.log(`${file.game}: no feed file`); failed++; continue }
  if (write) {
    for (const t of file.tips) { const r = ps5RowOf(releases.find((x) => x.id === t.release) ?? {}); if (r) t.ps5Row = r }
    writeFileSync(tipsDir + f, JSON.stringify(file, null, 1) + '\n')
  }
  const problems = checkTips(file, releases)
  for (const p of problems) console.log(p)
  failed += problems.length
  total += file.tips.length
  const shown = file.tips.filter(tipShows).length
  shownTotal += shown
  rows.push(`${file.game}: ${file.tips.length} tips from ${new Set(file.tips.map((t) => t.release)).size} releases, ${shown} show (official or reported PS5 row), ${file.tips.length - shown} held back (assumed)`)
}
console.log(rows.join('\n'))
console.log(`${rows.length} games, ${total} tips, ${shownTotal} would show, ${total - shownTotal} held back, ${failed} problems`)
process.exit(failed ? 1 : 0)
