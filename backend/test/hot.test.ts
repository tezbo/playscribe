import assert from 'node:assert/strict'
import { test } from 'node:test'
import { openDb } from '../src/db.ts'
import { hotGameIds, launchingGameIds, followedGameIds, hotPollMs, HOT_MAX, HOT_FIRST, HOT_LAUNCH_MAX, FAST_POLL_MS, HOT_POLL_MS } from '../src/hot.ts'
import { seedAutoGames } from '../src/ingest/autoRegistry.ts'
import { trackedGames } from '../src/ingest/pipeline.ts'
import * as store from '../src/store.ts'

const at = new Date('2026-11-20T12:00:00Z')
const seed = (db: ReturnType<typeof openDb>) => {
  store.upsertAutoGame(db, { id: 'launch-today', name: 'Launch Today', steamAppId: 1, ps5Release: '2026-11-20' })
  store.upsertAutoGame(db, { id: 'launch-soon', name: 'Launch Soon', steamAppId: 2, ps5Release: '2026-11-22' })
  store.upsertAutoGame(db, { id: 'launched-last-week', name: 'Launched Last Week', steamAppId: 3, ps5Release: '2026-11-13' })
  store.upsertAutoGame(db, { id: 'launched-long-ago', name: 'Launched Long Ago', steamAppId: 4, ps5Release: '2026-11-12' })
  store.upsertAutoGame(db, { id: 'launch-later', name: 'Launch Later', steamAppId: 5, ps5Release: '2026-11-23' })
  store.upsertAutoGame(db, { id: 'launch-month', name: 'Launch This Month', steamAppId: 6, ps5Release: '2026-11-01', ps5ReleasePrecision: 'month' })
  store.upsertAutoGame(db, { id: 'launch-no-steam', name: 'Launch No Steam', ps5Release: '2026-11-20' })
}

test('r060-dayone-patch-watch: a game is launching from 2 days before to 7 days after its exact PS5 day, soonest first', () => {
  const db = openDb(':memory:')
  seed(db)
  assert.deepEqual(launchingGameIds(db, at), ['launched-last-week', 'launch-today', 'launch-soon'])
})

test('r060-dayone-patch-watch: launching games join the hot set after the pinned list and ahead of recent patches', () => {
  const db = openDb(':memory:')
  seed(db)
  const hot = [...hotGameIds(db, at, ['pinned'])]
  assert.deepEqual(hot, ['pinned', 'launched-last-week', 'launch-today', 'launch-soon'])
  assert.equal(hotGameIds(db, at, Array.from({ length: HOT_MAX }, (_, i) => `p${i}`)).size, HOT_MAX)
})

test('r060-dayone-patch-watch: a derived game in its launch window is tracked without waiting for the auto slice', () => {
  const db = openDb(':memory:')
  seed(db)
  const ids = trackedGames(db, at).map((g) => g.id)
  assert.ok(ids.includes('launch-today') && ids.includes('launch-soon') && ids.includes('launched-last-week'))
  assert.ok(!ids.includes('launched-long-ago') && !ids.includes('launch-month') && !ids.includes('launch-no-steam'))
})

test('s-notes-faster-checks-library: followed games join the hot set after the pinned list, most followed first', () => {
  const db = openDb(':memory:')
  seed(db)
  store.upsertAutoGame(db, { id: 'followed-once', name: 'Followed Once', steamAppId: 7 })
  store.upsertAutoGame(db, { id: 'followed-twice', name: 'Followed Twice', steamAppId: 8 })
  const now = at.toISOString()
  const dev = db.prepare('INSERT INTO devices (id, key_hash, apns_token, environment, locale, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)')
  const fol = db.prepare('INSERT INTO follows (device_id, game_id, notify) VALUES (?, ?, ?)')
  for (const d of ['d1', 'd2']) dev.run(d, `h-${d}`, `t-${d}`, 'production', 'en', now, now)
  fol.run('d1', 'followed-once', 'all')
  fol.run('d1', 'followed-twice', 'all')
  fol.run('d2', 'followed-twice', 'major')
  assert.deepEqual(followedGameIds(db), ['followed-twice', 'followed-once'])
  assert.deepEqual([...hotGameIds(db, at, ['pinned'])], ['pinned', 'followed-twice', 'followed-once', 'launched-last-week', 'launch-today', 'launch-soon'])
})

test('s-notes-faster-checks-library: a hot game’s feed sources are due every 9 minutes, its page sources every 25', () => {
  for (const k of ['steamNews', 'rss', 'statuspage']) assert.equal(hotPollMs(k), FAST_POLL_MS)
  assert.ok(FAST_POLL_MS < 10 * 60_000)
  for (const k of ['html', 'ubisoft']) assert.equal(hotPollMs(k), HOT_POLL_MS)
})

test('bug-309: a game the index derives stores its exact day as "day", and joins the launch window like any other', () => {
  const db = openDb(':memory:')
  const auto = (id: string, igdbId: number, ps5Release: string, ps5ReleasePrecision?: 'month') => ({ id, igdbId, name: `Game ${id}`, steamAppId: igdbId * 10, ps5Release, ...(ps5ReleasePrecision ? { ps5ReleasePrecision } : {}) })
  seedAutoGames(db, [auto('exact', 9001, '2026-11-19'), auto('loose', 9002, '2026-11-20', 'month'), auto('old', 9003, '2026-10-01')] as Parameters<typeof seedAutoGames>[1])
  assert.equal(store.getGameRow(db, 'exact')!.ps5_release_precision, 'day')
  assert.deepEqual(launchingGameIds(db, at), ['exact'])
  assert.ok(hotGameIds(db, at, []).has('exact'))
  assert.deepEqual(trackedGames(db, at).map((g) => g.id).filter((id) => ['exact', 'loose', 'old'].includes(id)), ['exact'])
})

test('bug-309: in a busy week the hot set takes the launches nearest to their day and keeps room for recent patches; the full poll reads them all', () => {
  const db = openDb(':memory:')
  const days = ['2026-11-13', '2026-11-14', '2026-11-20', '2026-11-21']
  for (const [n, d] of days.entries()) for (let i = 0; i < 10; i++) store.upsertAutoGame(db, { id: `l${n}-${i}`, name: `L ${n} ${i}`, steamAppId: n * 10 + i + 1, ps5Release: d, ps5ReleasePrecision: 'day' })
  store.upsertAutoGame(db, { id: 'patched', name: 'Patched', steamAppId: 99 })
  store.upsertRelease(db, { gameId: 'patched', versionKey: '1.1', displayName: 'Update 1.1', kind: 'patch', kindBasis: 'inferred', announcedAt: '2026-11-19T00:00:00.000Z', notes: [], sourceId: 'steam' })
  const hot = [...hotGameIds(db, at, [])]
  assert.equal(hot.length, HOT_LAUNCH_MAX + 1)
  assert.equal(hot.filter((id) => id.startsWith('l2-')).length, 10)
  assert.ok(hot.includes('patched') && !hot.some((id) => id.startsWith('l0-')))
  assert.equal(trackedGames(db, at).filter((g) => /^l\d-/.test(g.id)).length, 40)
})

test('bug-309: a launching game keeps its place when players follow more games than the set holds', () => {
  const db = openDb(':memory:')
  seed(db)
  const now = at.toISOString()
  db.prepare('INSERT INTO devices (id, key_hash, apns_token, environment, locale, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)').run('d1', 'h', 't', 'production', 'en', now, now)
  for (let i = 0; i < HOT_MAX + 10; i++) {
    store.upsertAutoGame(db, { id: `followed-${i}`, name: `Followed ${i}`, steamAppId: 100 + i })
    db.prepare('INSERT INTO follows (device_id, game_id, notify) VALUES (?, ?, ?)').run('d1', `followed-${i}`, 'all')
  }
  const hot = [...hotGameIds(db, at, ['pinned'])]
  assert.equal(hot.length, HOT_MAX)
  for (const id of ['launched-last-week', 'launch-today', 'launch-soon']) assert.ok(hot.includes(id), id)
  // No followed game loses a place to them: the first 40 are as before, and the rest of the room goes to followed games.
  assert.equal(hot.filter((id) => id.startsWith('followed-')).length, HOT_MAX - 4)
  assert.equal(hot.slice(0, HOT_FIRST).filter((id) => id.startsWith('launch')).length, 0)
})
