import assert from 'node:assert/strict'
import { mkdtempSync, readFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { openDb } from '../src/db.ts'
import { seedGames, trackedGames } from '../src/ingest/pipeline.ts'
import { deadTokens, deviceRows, libraryMarks, pushLogRows, reportDead, scrubDevices, syncDevices, type RelayDevice } from '../src/push/relay.ts'
import { createHash } from 'node:crypto'
import { confirmPlatform } from '../src/confirm.ts'
import { publicSummary, runIngest } from '../src/ingest/pipeline.ts'
import { pushPs5Release, tokenSha } from '../src/push/notify.ts'
import type { Apns } from '../src/push/apns.ts'
import { fakeFetch, rss } from './helpers.ts'

const dev = (id: string, c: string, over: Partial<RelayDevice> = {}): RelayDevice => ({
  id, token: c.repeat(64), environment: 'production', locale: null, quiet: null, follows: [{ gameId: 'dawnwalker', notify: 'all' }], updated: '2026-11-05T00:00:00.000Z', ...over,
})

test('relay: devices load with their follows and quiet hours; unknown games are counted, not invented', async () => {
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  const r = syncDevices(db, [dev('d1', 'a', { quiet: { from: 1320, until: 420, timeZone: 'Australia/Sydney' }, follows: [{ gameId: 'dawnwalker', notify: 'major' }, { gameId: 'no-such-game', notify: 'all' }] })])
  assert.deepEqual(r, { devices: 1, hourly: 0, follows: 1, unknownFollows: 1 })
  const row = db.prepare('SELECT quiet_from, quiet_until, quiet_tz, environment FROM devices WHERE id = ?').get('d1') as any
  assert.deepEqual([row.quiet_from, row.quiet_until, row.quiet_tz, row.environment], [1320, 420, 'Australia/Sydney', 'production'])
  assert.equal((db.prepare('SELECT notify FROM follows WHERE device_id = ?').get('d1') as any).notify, 'major')
})

test('relay: one token is one device (the newest registration wins) and a second sync replaces the first', async () => {
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  syncDevices(db, [dev('old', 'a', { updated: '2026-11-01T00:00:00.000Z' }), dev('new', 'a', { updated: '2026-11-05T00:00:00.000Z' })])
  assert.deepEqual((db.prepare('SELECT id FROM devices').all() as any[]).map((r) => r.id), ['new'])
  syncDevices(db, [dev('other', 'b')])
  assert.deepEqual((db.prepare('SELECT id FROM devices').all() as any[]).map((r) => r.id), ['other'])
})

test('relay scrub: no device row and no token byte is left in the database file', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'relay-'))
  const path = join(dir, 'state.db')
  const db = openDb(path)
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  const token = 'c0ffee'.repeat(10) + 'abcd'
  syncDevices(db, [dev('d1', 'a', { token })])
  assert.equal(deviceRows(db), 1)
  scrubDevices(db)
  assert.equal(deviceRows(db), 0)
  db.close()
  assert.ok(!readFileSync(path).includes(token), 'the token must not survive in the file')
})

test('relay: a follow-list opt-in record (no token, ids only) loads, puts its games in the hourly tier, and leaves no token behind', async () => {
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  // A game outside the registry that a device could follow (an auto-onboarded one, say).
  db.prepare("INSERT INTO games (id, name, igdb_id, steam_app_id, auto, created_at) VALUES ('ninja-gaiden-4-1', 'Ninja Gaiden 4', 338121, 2560190, 1, '2026-11-11T00:00:00.000Z')").run()
  const optIn: RelayDevice = { id: 'o1', token: null, environment: null, locale: null, quiet: null, hourly: true, follows: [{ igdbId: 338121 }], updated: '2026-11-11T00:00:00.000Z' }
  const pushOnly = dev('p1', 'a', { follows: [{ gameId: 'dawnwalker', notify: 'all' }, { igdbId: 338121, notify: 'major' }] })
  const r = syncDevices(db, [optIn, pushOnly])
  assert.deepEqual(r, { devices: 2, hourly: 1, follows: 3, unknownFollows: 0 })
  const row = db.prepare('SELECT apns_token, environment, hourly FROM devices WHERE id = ?').get('o1') as any
  assert.deepEqual([row.apns_token, row.environment, row.hourly], [null, 'production', 1])
  assert.equal((db.prepare('SELECT notify FROM follows WHERE device_id = ?').get('o1') as any).notify, 'all')
  assert.ok(trackedGames(db).some((g) => g.id === 'ninja-gaiden-4-1'), 'the opted-in follow is polled hourly')
  // Without the opt-in the same follow addresses alerts only: the game is not tracked.
  syncDevices(db, [pushOnly])
  assert.ok(!trackedGames(db).some((g) => g.id === 'ninja-gaiden-4-1'), 'a push-only follow does not add a game to the hourly tier')
  // Two token-less records are two devices (dedupe is per token).
  syncDevices(db, [optIn, { ...optIn, id: 'o2' }])
  assert.equal(deviceRows(db), 2)
  scrubDevices(db)
  assert.equal(deviceRows(db), 0)
})

// r071-relay-dead-tokens
test('relay dead tokens: a dead push is noted by token hash (never the token), reported in batches of 6, and scrubbed', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'relay-dead-'))
  const path = join(dir, 'state.db')
  const db = openDb(path)
  const fetchFn = fakeFetch({
    'https://blog.playstation.com/feed/': rss([{ title: 'Black Myth: Wukong Update 1.2 detailed for PS5', link: 'https://blog.playstation.com/wukong', date: new Date().toISOString(), body: '<ul><li>Added new boss</li></ul>' }]),
  })
  await seedGames({ db, fetchFn, igdb: null })
  await runIngest({ db, fetchFn, igdb: null })
  const tokens = { gone: 'a1'.repeat(32), bad: 'b2'.repeat(32), wrongTopic: 'c3'.repeat(32), ok: 'd4'.repeat(32), busy: 'e5'.repeat(32) }
  syncDevices(db, Object.entries(tokens).map(([id, t]) => dev(id, 'x', { token: t, follows: [{ gameId: 'wukong', notify: 'all' }] })))
  const answers: Record<string, { status: number; reason?: string }> = {
    [tokens.gone]: { status: 410, reason: 'Unregistered' },
    [tokens.bad]: { status: 400, reason: 'BadDeviceToken' },
    [tokens.wrongTopic]: { status: 400, reason: 'DeviceTokenNotForTopic' },
    [tokens.ok]: { status: 200 },
    [tokens.busy]: { status: 429, reason: 'TooManyRequests' },
  }
  const apns = { send: async (t: string) => answers[t] } as unknown as Apns
  const id = (db.prepare("SELECT id FROM releases WHERE game_id = 'wukong'").get() as { id: string }).id
  confirmPlatform(db, id, 'ps5', { sourceId: 'playstation-blog', version: '01.006.000' })
  const out = await pushPs5Release(db, apns, id, { maxAgeHours: 72 })
  assert.deepEqual([out.sent, out.failed], [1, 4])
  const reports = deadTokens(db)
  assert.deepEqual(reports.map((r) => r.id), ['bad', 'gone', 'wrongTopic'], 'a 429 is not a dead token')
  assert.equal(reports.find((r) => r.id === 'gone')!.tokenSha, createHash('sha256').update(tokens.gone).digest('hex'))
  assert.equal(tokenSha(tokens.gone.toUpperCase()), reports.find((r) => r.id === 'gone')!.tokenSha, 'hashed lower-case, as the relay stores it')
  assert.ok(reports.every((r) => !Object.values(tokens).some((t) => JSON.stringify(r).includes(t))), 'no token in a report')

  // Twelve reports go as two batches of 6; a refused batch is counted, not thrown.
  const many = Array.from({ length: 13 }, (_, i) => ({ id: `d${i}`, tokenSha: '0'.repeat(64) }))
  const bodies: any[] = []
  const relay = (async (url: string, init: RequestInit) => {
    const body = JSON.parse(String(init.body))
    bodies.push({ url, auth: (init.headers as Record<string, string>).authorization, n: body.devices.length })
    if (bodies.length === 3) return new Response('{"error":"nope"}', { status: 500 })
    return Response.json({ removed: body.devices.length - 1, cleared: 1, skipped: 0 })
  }) as typeof fetch
  const r = await reportDead(many, 'https://relay.test', 'adm', relay)
  assert.deepEqual(bodies.map((b) => b.n), [6, 6, 1])
  assert.ok(bodies.every((b) => b.url === 'https://relay.test/admin/devices/dead' && b.auth === 'Bearer adm'))
  assert.deepEqual(r, { removed: 10, cleared: 2, skipped: 0, failedBatches: 1 })

  // The notes go with the devices, before anything is published.
  assert.equal(deviceRows(db), 8)
  scrubDevices(db)
  assert.equal(deviceRows(db), 0)
  db.close()
  const bytes = readFileSync(path)
  for (const rep of reports) assert.ok(!bytes.includes(rep.tokenSha), 'no token hash survives the scrub')
})

test('s-081-delete-my-data: the push log names device ids, so scrubDevices empties it and deviceRows counts it', async () => {
  const { openDb } = await import('../src/db.ts')
  const db = openDb(':memory:')
  db.prepare('INSERT INTO push_log (release_id, device_id, status, reason, sent_at) VALUES (?, ?, ?, ?, ?)').run('g@1', 'dev-1', 200, null, '2026-12-01T00:00:00Z')
  assert.equal(pushLogRows(db), 1)
  scrubDevices(db)
  assert.equal(pushLogRows(db), 0)
})

test('t-081: what is published about alert timing holds overall figures only, and the scrub proves it', async () => {
  const { openDb } = await import('../src/db.ts')
  const { lagFileProblems, lagStats, lagStatsSummary, lagSummary, publicLagStats } = await import('../src/alertLag.ts')
  const db = openDb(':memory:')
  const ins = db.prepare('INSERT INTO alert_lags (release_id, game_id, hours, library, top300, measured_at) VALUES (?, ?, ?, ?, ?, ?)')
  ins.run('followed@1', 'followed', 9, 1, 0, new Date().toISOString())
  ins.run('other@1', 'other', 3, 0, 1, new Date().toISOString())
  const stats = lagStats(db, 7)
  assert.equal(lagFileProblems({ groups: stats }).length, 1)
  assert.deepEqual(publicLagStats(stats).map((s) => s.group), ['top300', 'all'])
  assert.deepEqual(lagFileProblems({ groups: publicLagStats(stats) }), [])
  assert.doesNotMatch(lagStatsSummary(publicLagStats(stats)), /library/i)
  assert.doesNotMatch(lagSummary([{ releaseId: 'followed@1', gameId: 'followed', hours: 9, library: true }], 72, true)!, /library/i)
  assert.equal(libraryMarks(db), 1)
  scrubDevices(db)
  assert.equal(libraryMarks(db), 0)
  assert.equal((db.prepare('SELECT COUNT(*) AS n FROM alert_lags').get() as { n: number }).n, 2)
})

test('t-081: the run summary in the public log counts the sources read and names only those that failed', () => {
  const out = publicSummary({ polled: ['quiet-game-steam', 'other-steam'], skipped: ['late-game-news'], errors: [{ sourceId: 'broken-steam', error: '404' }], created: [], revised: [], review: 0 })
  assert.deepEqual([out.polled, out.skipped], [2, 1])
  assert.doesNotMatch(JSON.stringify(out), /quiet-game|other-steam|late-game/)
  assert.match(JSON.stringify(out), /broken-steam/)
  assert.match(readFileSync(new URL('../src/cli/ingest.ts', import.meta.url), 'utf8'), /console\.log\(JSON\.stringify\(publicSummary\(summary\)/)
})
