import assert from 'node:assert/strict'
import { test } from 'node:test'
import { openDb } from '../src/db.ts'
import { ps5DatelessFromIndex } from '../src/ingest/pipeline.ts'
import * as store from '../src/store.ts'

// bug-107: a game the PS5 index gives no PS5 date and no PS4 date is not on PS5, so no "assumed" PS5 row may stand for it.
const rel = (db: ReturnType<typeof openDb>, gameId: string, ver: string, ps5: 'assumed' | 'official') => {
  const id = store.upsertRelease(db, { gameId, versionKey: ver, displayName: ver, kind: 'patch', kindBasis: 'studio', announcedAt: '2026-11-01T00:00:00Z', notes: [], sourceId: `${gameId}-steam` }).id
  store.upsertPlatform(db, id, 'pc', { status: 'live', verification: 'official', liveAt: null })
  store.upsertPlatform(db, id, 'ps5', { status: 'live', verification: ps5, liveAt: null })
  return id
}
const ps5Of = (db: ReturnType<typeof openDb>, id: string) => db.prepare("SELECT verification FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(id) as { verification: string } | undefined

test('index: games with no PS5 date and no PS4 date are listed; dated ones and PS4-era ones are not', () => {
  const ids = ps5DatelessFromIndex()!
  assert.ok(ids.has(3070), 'Euro Truck Simulator 2: PS5 TBD, no PS4 date')
  assert.ok(!ids.has(1942), 'The Witcher 3 has a PS5 date')
  assert.ok(!ids.has(2117), 'DayZ has a PS4 date and plays on PS5')
})

test('assumed PS5 rows of a game with no PS5 date are dropped everywhere; dated games and games with a stated PS5 row keep theirs', () => {
  const db = openDb(':memory:')
  store.upsertAutoGame(db, { id: 'ets2', name: 'Euro Truck Simulator 2', igdbId: 3070, steamAppId: 227300 })
  store.upsertAutoGame(db, { id: 'witcher', name: 'The Witcher 3', igdbId: 1942, steamAppId: 292030 })
  store.upsertAutoGame(db, { id: 'popcorn', name: 'Popcorn Rocket', igdbId: 226021, steamAppId: 1 })
  const a = rel(db, 'ets2', '1.0', 'assumed')
  const b = rel(db, 'witcher', '1.0', 'assumed')
  const c = rel(db, 'popcorn', '1.0', 'official')
  const c2 = rel(db, 'popcorn', '1.1', 'assumed')
  assert.equal(store.dropAssumedPs5Undated(db, [...ps5DatelessFromIndex()!]), 1)
  assert.equal(ps5Of(db, a), undefined, 'no PS5 row on a game with no PS5 date')
  assert.equal(ps5Of(db, b)?.verification, 'assumed', 'a dated game keeps its assumed row')
  assert.equal(ps5Of(db, c)?.verification, 'official')
  assert.equal(ps5Of(db, c2)?.verification, 'assumed', 'the studio says PS5 for Popcorn Rocket, whatever the index lacks')
  assert.equal(store.dropAssumedPs5Undated(db, [...ps5DatelessFromIndex()!]), 0, 'safe to run every ingest')
})
