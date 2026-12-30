import assert from 'node:assert/strict'
import { readFileSync, writeFileSync } from 'node:fs'
import { test } from 'node:test'
import { openDb, type DB } from '../src/db.ts'
import { SHAPE_STAMP } from '../src/export.ts'
import { goneLines, liveStamp, reshaped } from '../src/shape.ts'
import { getRelease } from '../src/store.ts'

const at = (f: string) => new URL(`./fixtures/${f}`, import.meta.url)
const load = (f: string) => JSON.parse(readFileSync(at(f), 'utf8'))

const insert = (db: DB, table: string, row: Record<string, any>) => {
  const keys = Object.keys(row)
  db.prepare(`INSERT INTO ${table} (${keys.join(', ')}) VALUES (${keys.map(() => '?').join(', ')})`).run(...keys.map((k) => row[k]))
}

// Eight real updates as the live feed stored them on 30 Dec 2026, and what the feed writes for them. When the writing changes, this fails until
// the stamp is raised; then `UPDATE_SHAPE=1 npm test` records the new answer. #1146 and #1154 both shipped without the stamp.
test('shape stamp: a change to how stored releases are written needs SHAPE_STAMP raised', () => {
  const sample = load('shape-sample.json') as { games: Record<string, any>[]; releases: Record<string, any>[]; platforms: Record<string, any>[] }
  const db = openDb(':memory:')
  for (const g of sample.games) insert(db, 'games', g)
  for (const r of sample.releases) insert(db, 'releases', r)
  for (const p of sample.platforms) insert(db, 'platform_releases', p)
  const releases = JSON.parse(JSON.stringify(sample.releases.map((r) => getRelease(db, r.id))))
  const recorded = load('shape-expected.json') as { stamp: string; releases: any[] }
  if (process.env.UPDATE_SHAPE === '1' && SHAPE_STAMP > recorded.stamp) {
    writeFileSync(at('shape-expected.json'), JSON.stringify({ stamp: SHAPE_STAMP, releases }, null, 1) + '\n')
    return
  }
  assert.deepEqual(releases, recorded.releases, SHAPE_STAMP > recorded.stamp
    ? 'The stamp is raised. Record the new answer: UPDATE_SHAPE=1 npm test'
    : 'Stored releases are written differently: raise SHAPE_STAMP in src/export.ts, then record the new answer with UPDATE_SHAPE=1 npm test')
})

test('feed-state-check helpers: reshaped releases, the live stamp and every line that leaves', () => {
  const rel = (id: string, updatedAt: string, ...lines: string[]) => ({ id, updatedAt, notes: [{ title: 'Changes', items: lines.map((text) => ({ text })) }] })
  const before = new Map([['g', [rel('g@1', '2026-01-01', 'Fixed a crash.', 'Thanks!', 'Thanks!'), rel('g@2', '2026-01-02', 'Added a mode.')]]])
  const after = new Map([['g', [rel('g@1', '2026-01-01', 'Fixed a crash.', 'Thanks!'), rel('g@2', '2026-02-02', 'Added two modes.')]]])
  assert.deepEqual(reshaped(before, after), ['g@1'], 'g@2 has a new updatedAt, so apps read it anyway')
  assert.deepEqual(reshaped(before, new Map([['g', [{ notes: before.get('g')![0]!.notes, updatedAt: '2026-01-01', id: 'g@1' }]]])), [], 'key order is not a change')
  assert.equal(liveStamp([{ updatedAt: '2026-01-03' }, { updatedAt: null }, { updatedAt: '2026-01-02' }]), '2026-01-02')
  assert.deepEqual(goneLines(before, after), [{ id: 'g@1', lines: ['Thanks!'] }, { id: 'g@2', lines: ['Added a mode.'] }])
})
