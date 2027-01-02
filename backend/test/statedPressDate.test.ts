import { test } from 'node:test'
import assert from 'node:assert/strict'
import { openDb } from '../src/db.ts'
import { pressStatedDate } from '../src/ingest/pipeline.ts'
import { alertFromOf, ALERT_MAX_AGE_HOURS } from '../src/alerts.ts'
import { stuckAnnounced } from '../src/quality.ts'
import * as store from '../src/store.ts'

// bug-317: two Gran Turismo 7 updates read "announced" weeks after their day, though each article gave the day. The sentences are the articles' own.
test('bug-317: the day a press article gives is read', () => {
  assert.equal(pressStatedDate('The next major update for Gran Turismo 7, due out on 10th December, will include tons of content.', '2026-12-05T19:45:00.000Z'), '2026-12-10T20:00:00.000Z')
  assert.equal(pressStatedDate('The PS5/PS4 racing game will get this major update on 14th October, 2026, as shown in this new trailer', '2026-10-05T10:00:00.000Z'), '2026-10-14T20:00:00.000Z')
  assert.equal(pressStatedDate('Both Ellen Joe and Astra Yao will headline v4.8, coming on 23rd December.', '2026-12-14T00:00:00.000Z'), '2026-12-23T20:00:00.000Z')
  assert.equal(pressStatedDate('but the PS5 update landing on 9th May 2024 should fix it for good', '2024-05-02T10:00:00.000Z'), '2024-05-09T20:00:00.000Z')
  assert.equal(pressStatedDate('The update arrives on January 14 and adds cars.', '2026-12-05T10:00:00.000Z'), '2027-01-14T20:00:00.000Z')
})

test('bug-317: no day, a past day, a far day or an impossible one gives no date', () => {
  for (const t of ['The update is coming soon.', "it's set to arrive sometime in December", 'The update, released on 3rd December, adds cars.', 'The update arrives on 30th June 2027.', 'The update arrives on 31st February.', 'The game launched on 4th March, 2022.'])
    assert.equal(pressStatedDate(t, '2026-12-05T10:00:00.000Z'), null, t)
})

test('bug-317: a day given for something else is not the update’s day (Quinn’s lines on #1223)', () => {
  for (const t of [
    'The DLC launches on PC on 12th December; the PS5 version has no date.',
    'The game is coming to Xbox on 20th January 2027.',
    'Update 1.50, which released on 3rd December, arrives alongside a sale ending on 20th December.',
    'The studio will be at The Game Awards on 11th December.',
    'Season 9 launches on December 10 and the next update arrives on December 17.',
    'The update launches on 12th December on Steam. The PS5 version of the update arrives later.',
    'The new comic is coming on 15th December.',
  ]) assert.equal(pressStatedDate(t, '2026-12-05T10:00:00.000Z'), null, t)
  assert.equal(pressStatedDate('The update launches on 12th December on PC and PS5.', '2026-12-05T10:00:00.000Z'), '2026-12-12T20:00:00.000Z')
})

const seed = () => {
  const db = openDb(':memory:')
  db.prepare("INSERT INTO games (id, name, created_at) VALUES ('gt7', 'Gran Turismo 7', '2026-11-01T00:00:00.000Z')").run()
  const id = store.upsertRelease(db, { gameId: 'gt7', versionKey: 'major-2026-12-05', displayName: 'PS5 update', kind: 'silent', kindBasis: 'inferred', announcedAt: '2026-12-05T19:45:00.000Z', notes: [], sourceId: 'pushsquare' }).id
  store.upsertPlatform(db, id, 'ps5', { status: 'announced', verification: 'reported' })
  const row = () => db.prepare("SELECT status, live_at, alert_from FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(id) as { status: string; live_at: string; alert_from: string | null }
  return { db, id, row }
}

test('bug-317: a stored row takes its article’s day, goes live once that day is over, and sends no alert', () => {
  const { db, id, row } = seed()
  store.setPressDates(db, { [id]: '2026-12-10T20:00:00.000Z' })
  assert.equal(store.promoteStated(db, new Date('2026-12-10T12:00:00.000Z')), 0)
  assert.equal(row().status, 'announced')
  const at = new Date('2026-12-10T20:30:00.000Z')
  assert.equal(store.promoteStated(db, at), 1)
  assert.equal(row().status, 'live')
  assert.equal(JSON.parse(row().live_at).verification, 'reported')
  const from = alertFromOf(row(), at.getTime())
  assert.ok(from && at.getTime() - Date.parse(from) > ALERT_MAX_AGE_HOURS * 3600e3, 'past the alert window: a date in an article is not someone seeing the update out')
})

test('bug-317: a row that is live, or already has a date, keeps its own', () => {
  const { db, id, row } = seed()
  store.upsertPlatform(db, id, 'ps5', { status: 'live', verification: 'reported', liveAt: store.field('2026-12-09T10:00:00.000Z', 'reported', 'pushsquare') })
  store.setPressDates(db, { [id]: '2026-12-10T20:00:00.000Z' })
  assert.equal(JSON.parse(row().live_at).value, '2026-12-09T10:00:00.000Z')
})

test('bug-317: the check lists a game whose newest PS5 row has been announced for more than 14 days', () => {
  const r = (id: string, announcedAt: string, status: string) => ({ id, announcedAt, platforms: [{ platform: 'ps5', status }] })
  const now = Date.parse('2027-01-02T00:00:00.000Z')
  const file = (...releases: ReturnType<typeof r>[]) => [{ game: { id: 'gt7' }, releases }]
  assert.deepEqual(stuckAnnounced(file(r('gt7@a', '2026-12-05T00:00:00.000Z', 'announced'), r('gt7@b', '2026-08-19T00:00:00.000Z', 'live')), now), ['gt7: its newest PS5 update (gt7@a) has been "announced" for 28 days'])
  assert.deepEqual(stuckAnnounced(file(r('gt7@a', '2026-12-25T00:00:00.000Z', 'announced')), now), [])
  assert.deepEqual(stuckAnnounced(file(r('gt7@c', '2026-12-20T00:00:00.000Z', 'live'), r('gt7@a', '2026-12-05T00:00:00.000Z', 'announced')), now), [])
})
