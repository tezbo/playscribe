// Checks every tips file in src/sources/tips/ against a feed snapshot, and reports per game how many tips were made and from which releases.
// Usage: npx tsx scripts/tips-check.ts <feed dir holding v1/>   (exits 1 when any tip fails)
import { readdirSync, readFileSync } from 'node:fs'
import { checkTips, type TipFile } from '../src/tips.ts'

const dir = process.argv[2]
if (!dir) { console.error('usage: tips-check.ts <feed dir holding v1/>'); process.exit(2) }
const tipsDir = new URL('../src/sources/tips/', import.meta.url).pathname
let failed = 0
let total = 0
const rows: string[] = []
for (const f of readdirSync(tipsDir).filter((x) => x.endsWith('.json')).sort()) {
  const file = JSON.parse(readFileSync(tipsDir + f, 'utf8')) as TipFile
  let releases = []
  try { releases = JSON.parse(readFileSync(`${dir}/v1/games/${file.game}.json`, 'utf8')).releases } catch { console.log(`${file.game}: no feed file`); failed++; continue }
  const problems = checkTips(file, releases)
  for (const p of problems) console.log(p)
  failed += problems.length
  total += file.tips.length
  rows.push(`${file.game}: ${file.tips.length} tips from ${new Set(file.tips.map((t) => t.release)).size} releases`)
}
console.log(rows.join('\n'))
console.log(`${rows.length} games, ${total} tips, ${failed} problems`)
process.exit(failed ? 1 : 0)
