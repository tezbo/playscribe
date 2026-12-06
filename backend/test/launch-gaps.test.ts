import assert from 'node:assert/strict'
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { launchGaps } from '../scripts/launch-gaps.ts'

// bug-101: Call of Duty: Modern Warfare 4 (PS5 launch 23 Oct 2026) sat on "No updates yet" for six weeks and nothing flagged it.
const feed = (entry: Record<string, unknown>) => {
  const dir = mkdtempSync(join(tmpdir(), 'gaps-'))
  mkdirSync(join(dir, 'v1', 'games'), { recursive: true })
  writeFileSync(join(dir, 'v1', 'index.json'), JSON.stringify({ games: [{ id: 'cod-mw4', igdbId: 403310, name: 'Call of Duty: Modern Warfare 4', ...entry }] }))
  writeFileSync(join(dir, 'v1', 'games', 'cod-mw4.json'), JSON.stringify({ releases: [] }))
  return dir
}
const mw4 = (gaps: ReturnType<typeof launchGaps>) => gaps.find((g) => g.igdbId === 403310)

test('launch gaps: a top-300 game 14+ days past PS5 launch with no update and no reason is flagged', () => {
  const index = JSON.parse(readFileSync(new URL('../../ios/Playscribe/Resources/Data/ps5-index.json', import.meta.url), 'utf8')).games
  assert.equal(index.find((g: { i: number }) => g.i === 403310)?.d, '2026-10-23', 'fixture assumes the index launch date')
  const gaps = launchGaps(feed({}), { today: '2026-12-05', notes: [] })
  assert.deepEqual(mw4(gaps), { rank: mw4(gaps)!.rank, name: 'Call of Duty: Modern Warfare 4', igdbId: 403310, launched: '2026-10-23', days: 43, reason: null })
  // Inside the first 14 days a game may simply not have patched yet.
  assert.equal(mw4(launchGaps(feed({}), { today: '2026-11-05', notes: [] })), undefined)
})

test('launch gaps: patchSource false or a current note is a reason; a note older than 30 days is not', () => {
  assert.equal(mw4(launchGaps(feed({ patchSource: false }), { today: '2026-12-05', notes: [] }))?.reason, 'patchSource false')
  assert.equal(mw4(launchGaps(feed({}), { today: '2026-12-05', notes: [{ igdbId: 403310, checked: '2026-12-01' }] }))?.reason, 'note')
  assert.equal(mw4(launchGaps(feed({}), { today: '2026-12-05', notes: [{ igdbId: 403310, checked: '2026-10-01' }] }))?.reason, 'note expired')
})

test('launch-gap-notes.json: every entry names the game, what was checked, who does what next, and a date', () => {
  const { games } = JSON.parse(readFileSync(new URL('../scripts/launch-gap-notes.json', import.meta.url), 'utf8'))
  for (const g of games) {
    assert.ok(Number.isInteger(g.igdbId) && g.name && g.reason && g.next, JSON.stringify(g))
    assert.match(g.checked, /^\d{4}-\d{2}-\d{2}$/)
  }
})
