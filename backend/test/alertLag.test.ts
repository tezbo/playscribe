import { test } from 'node:test'
import assert from 'node:assert/strict'
import { openDb } from '../src/db.ts'
import * as store from '../src/store.ts'
import { alertLags, lagSummary, median } from '../src/alertLag.ts'

const at = new Date('2026-12-02T12:00:00Z')
const hoursAgo = (n: number) => new Date(at.getTime() - n * 3_600_000).toISOString()

const seed = () => {
  const db = openDb(':memory:')
  for (const id of ['followed', 'other']) store.upsertGame(db, { id, name: id })
  const rel = db.prepare("INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at) VALUES (?, ?, ?, 'P', 'patch', 'studio', ?, '[]', '[]', 'h', ?, ?)")
  const ps5 = db.prepare("INSERT INTO platform_releases (release_id, platform, status, live_at, verification, updated_at) VALUES (?, 'ps5', 'live', ?, 'official', ?)")
  const add = (game: string, v: string, live: string | null) => {
    const id = `${game}@${v}`
    rel.run(id, game, v, at.toISOString(), at.toISOString(), at.toISOString())
    ps5.run(id, live === null ? null : JSON.stringify({ value: live, verification: 'official', sourceId: 's', checkedAt: at.toISOString() }), at.toISOString())
    return id
  }
  db.prepare("INSERT INTO devices (id, key_hash, environment, created_at, updated_at) VALUES ('d1', 'k', 'production', ?, ?)").run(at.toISOString(), at.toISOString())
  db.prepare("INSERT INTO follows (device_id, game_id, notify) VALUES ('d1', 'followed', 'all')").run()
  return { db, add }
}

test('alert lag: hours from PS5 live to the run that first claims it, library games marked, late finds counted apart', () => {
  const { db, add } = seed()
  const ids = [add('followed', '1', hoursAgo(2)), add('followed', '2', hoursAgo(6)), add('other', '1', hoursAgo(1)), add('other', '2', hoursAgo(200)), add('other', '3', null)]
  const rows = alertLags(db, [...ids, ids[0]!, 'missing@1'], at)
  assert.deepEqual(rows.map((r) => [r.releaseId, Math.round(r.hours), r.library]), [
    ['followed@1', 2, true], ['followed@2', 6, true], ['other@1', 1, false], ['other@2', 200, false],
  ])
  const md = lagSummary(rows, 72)!
  assert.match(md, /Library games: 2 updates, median 4\.0 h, worst 6\.0 h \(followed@2\)/)
  assert.match(md, /All games: 3 updates, median 2\.0 h, worst 6\.0 h \(followed@2\)/)
  assert.match(md, /1 first seen more than 72 h after going live/)
  assert.equal(lagSummary([], 72), null)
  assert.match(lagSummary(alertLags(db, [ids[2]!], at), 72)!, /Library games: none this run/)
})

test('median', () => {
  assert.equal(median([]), null)
  assert.equal(median([3, 1, 2]), 2)
  assert.equal(median([4, 1, 3, 2]), 2.5)
})
