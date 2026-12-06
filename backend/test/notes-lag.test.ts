import assert from 'node:assert/strict'
import { test } from 'node:test'
import { lagStats, lagStatsSummary, percentile, recordLags } from '../src/alertLag.ts'
import { openDb } from '../src/db.ts'

// s-notes-alert-lag-headline: how long players wait between a PS5 update and its notes, kept per update and reported over 7 days.
test('notes lag: kept once per update with PS5 notes, late finds and note-less or PC-only releases left out; median, p90 and worst 5 per group', () => {
  const db = openDb(':memory:')
  const t = new Date().toISOString()
  db.prepare("INSERT INTO games (id, name, igdb_id, created_at) VALUES ('g', 'Game', 1, ?)").run(t)
  const notes = (pcOnly: boolean) => JSON.stringify([{ title: 'Fixes', items: [{ text: 'Fixed a crash', category: 'fixed', pcOnly, ps5ProOnly: false }] }])
  const rel = (id: string, n: string) => db.prepare("INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at) VALUES (?, 'g', ?, ?, 'patch', 'studio', ?, ?, '[]', 'h', ?, ?)").run(id, id, id, t, n, t, t)
  for (let i = 1; i <= 10; i++) rel(`g@${i}`, notes(false))
  rel('g@pc', notes(true))
  rel('g@none', '[]')
  const rows = Array.from({ length: 10 }, (_, i) => ({ releaseId: `g@${i + 1}`, gameId: 'g', hours: i + 1, library: i < 4, top300: i % 2 === 0 }))
  const kept = recordLags(db, [...rows, { releaseId: 'g@pc', gameId: 'g', hours: 1, library: true }, { releaseId: 'g@none', gameId: 'g', hours: 1, library: true }, { releaseId: 'g@1', gameId: 'g', hours: 99, library: true }], 72)
  assert.equal(kept, 10, 'PC-only and note-less releases wait for their PS5 notes; a release is measured once')
  assert.equal(recordLags(db, [{ releaseId: 'g@1', gameId: 'g', hours: 50, library: true }], 72), 0)
  const [library, top, all] = lagStats(db, 7)
  assert.deepEqual([all!.n, all!.median, all!.p90, all!.worst.map((w) => w.hours)], [10, 5.5, 9, [10, 9, 8, 7, 6]])
  assert.deepEqual([library!.n, library!.median], [4, 2.5])
  assert.deepEqual([top!.n, top!.worst[0]!.releaseId], [5, 'g@9'])
  assert.equal(percentile([], 90), null)
  assert.match(lagStatsSummary([library!, top!, all!]), /Top-300 games: 5 updates, median 5\.0 h, p90 9\.0 h/)
})
