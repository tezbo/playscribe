// bug-342: Elden Ring's PS5 updates after 1.14 showed as PC updates, because the Steam posts never name PS5 and the publisher's page does.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { openDb } from '../src/db.ts'
import { confirmPs5, seedGames } from '../src/ingest/pipeline.ts'
import { alertFromOf, ALERT_MAX_AGE_HOURS } from '../src/alerts.ts'
import { registry } from '../src/registry.ts'
import * as store from '../src/store.ts'

const page = 'https://example.com/news/patch-2'
const offline = (async () => { throw new Error('offline') }) as unknown as typeof fetch
const fresh = async () => {
  const db = openDb(':memory:')
  await seedGames({ db, igdb: null, fetchFn: offline, log: () => {} })
  return db
}
const ps5 = (db: ReturnType<typeof openDb>, id: string) => {
  const r = db.prepare("SELECT * FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(id) as { status: string; verification: string; live_at: string; alert_from: string | null }
  return { ...r, at: JSON.parse(r.live_at).value as string }
}
const steam = (db: ReturnType<typeof openDb>, key: string, at: string) => {
  const notes = [{ title: 'Bug Fixes', items: [{ text: 'Fixed a crash.', ps5ProOnly: false, pcOnly: false, category: 'fixed' as const }] }]
  store.upsertRelease(db, { gameId: 'elden-ring', versionKey: key, displayName: `Patch ${key}`, kind: 'patch', kindBasis: 'studio', announcedAt: at, notes, sourceId: 'elden-ring-steam' })
  store.addLinks(db, `elden-ring@${key}`, { steamNotes: 'https://store.steampowered.com/news/app/1/view/2' })
  store.upsertPlatform(db, `elden-ring@${key}`, 'ps5', { status: 'live', verification: 'assumed', liveAt: store.field(at, 'assumed', 'elden-ring-steam') })
}

test('a confirmed version turns official, keeps its notes and its own time, and links the page', async () => {
  const db = await fresh()
  steam(db, '9.1', '2026-08-27T14:00:22.000Z')
  assert.equal(store.applyPs5Confirmed(db, { 'elden-ring': { '9.1': { at: '2026-08-27T07:00:00Z', page } } }), 1)
  const r = ps5(db, 'elden-ring@9.1')
  assert.deepEqual([r.status, r.verification, r.at], ['live', 'official', '2026-08-27T14:00:22.000Z'])
  const rel = db.prepare("SELECT notes, links FROM releases WHERE id = 'elden-ring@9.1'").get() as { notes: string; links: string }
  assert.match(rel.notes, /Fixed a crash/)
  assert.deepEqual(JSON.parse(rel.links), { ps5Page: page, steamNotes: 'https://store.steampowered.com/news/app/1/view/2' })
  assert.equal(store.applyPs5Confirmed(db, { 'elden-ring': { '9.1': { at: '2026-08-27T07:00:00Z', page } } }), 0, 'a second run changes nothing')
})

test('a page dated more than a day from the post gives its own day', async () => {
  const db = await fresh()
  steam(db, '9.2', '2025-07-30T07:32:58.000Z')
  store.applyPs5Confirmed(db, { 'elden-ring': { '9.2': { at: '2025-07-31T09:00:00Z', page } } })
  assert.equal(ps5(db, 'elden-ring@9.2').at, '2025-07-31T09:00:00.000Z')
})

test('a version the feed lacks becomes an update with no notes, and a later post fills it', async () => {
  const db = await fresh()
  store.applyPs5Confirmed(db, { 'elden-ring': { '9.3': { at: '2026-10-20T07:00:00Z', page }, '9.4': { at: '2026-10-21T07:00:00Z', page, hotfix: true } }, 'no-such-game': { '1': { at: '2026-10-20T07:00:00Z', page } } })
  const name = (id: string) => (db.prepare('SELECT display_name FROM releases WHERE id = ?').get(id) as { display_name: string }).display_name
  assert.deepEqual([name('elden-ring@9.3'), name('elden-ring@9.4')], ['Patch 9.3', 'Hotfix 9.4'])
  store.applyPs5Confirmed(db, { 'elden-ring': { '9.5': { at: '2026-10-22T07:00:00Z', page, changes: { 'Bug fixes': ['Fixed a fall through the floor.'] } } } })
  assert.deepEqual(JSON.parse((db.prepare("SELECT notes FROM releases WHERE id = 'elden-ring@9.5'").get() as { notes: string }).notes), [{ title: 'Bug fixes', items: [{ text: 'Fixed a fall through the floor.', ps5ProOnly: false, pcOnly: false, category: 'fixed' }] }])
  steam(db, '9.3', '2026-10-20T12:00:00.000Z')
  assert.match((db.prepare("SELECT notes FROM releases WHERE id = 'elden-ring@9.3'").get() as { notes: string }).notes, /Fixed a crash/)
  assert.equal(ps5(db, 'elden-ring@9.3').verification, 'official')
})

test('no old confirmed update can send an alert: its alert time is its own date', async () => {
  const db = openDb(':memory:')
  await seedGames({ db, igdb: null, fetchFn: offline, log: () => {} })
  confirmPs5({ db, log: () => {} })
  const at = Date.parse('2027-01-02T00:00:00Z')
  const rows = Object.entries(registry.games).flatMap(([g, x]) => Object.keys(x.ps5Confirmed ?? {}).map((k) => `${g}@${k}`))
  assert.ok(rows.includes('elden-ring@1.17.2') && rows.includes('elden-ring-nightreign@1.03.5'))
  for (const id of rows) assert.ok(at - Date.parse(alertFromOf(ps5(db, id), at)!) > ALERT_MAX_AGE_HOURS * 3600e3, id)
})
