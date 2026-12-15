import assert from 'node:assert/strict'
import { mkdtempSync, mkdirSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { ps5Coverage } from '../scripts/ps5-coverage.ts'

// data-top300-index-fixes (7 Dec 2026): a top-300 game the index has no PS5 date for (precision TBD, no day) is not out on PS5, so it is not a gap.
test('coverage: games with a TBD PS5 date and no day are left out of the released count, dated games stay', () => {
  const dir = mkdtempSync(join(tmpdir(), 'cov-'))
  mkdirSync(join(dir, 'v1', 'games'), { recursive: true })
  writeFileSync(join(dir, 'v1', 'index.json'), JSON.stringify({ games: [] }))
  const { rows } = ps5Coverage(dir, 300, '2026-12-07')
  const names = new Set(rows.map((r) => r.name))
  for (const n of ['Phantom Blade: Executioners', 'Rideshare "Stimulator"', 'Euro Truck Simulator 2', 'Pao Pao']) assert.ok(!names.has(n), `${n} is not out on PS5 yet`)
  assert.ok(names.has('Grand Theft Auto VI'), 'a dated, released game is still counted')
  assert.ok(names.has('Kingdom Hearts III'))
  // Supermarket Simulator was TBD on 7 Dec; the 15 Dec index rebuild gives it PS5 release 12 Nov 2026, so it is a dated game now.
  assert.ok(names.has('Supermarket Simulator'), 'a game IGDB now dates as out on PS5 is counted')
})

test('coverage: a TBD PS5 date with a PS4 date (DayZ, which plays on PS5) still counts', () => {
  const dir = mkdtempSync(join(tmpdir(), 'cov-'))
  mkdirSync(join(dir, 'v1', 'games'), { recursive: true })
  writeFileSync(join(dir, 'v1', 'index.json'), JSON.stringify({ games: [] }))
  assert.ok(ps5Coverage(dir, 300, '2026-12-07').rows.some((r) => r.name === 'DayZ'))
})
