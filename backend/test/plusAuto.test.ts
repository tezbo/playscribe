// r050-plus-card: automatic lineup from Push Square's monthly announcement, with manual override.
import assert from 'node:assert/strict'
import { mkdtempSync, readFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { openDb } from '../src/db.ts'
import { exportStatic } from '../src/export.ts'
import { announcementLinks, fetchPlus, parsePlusEssential, storedPlusMonths } from '../src/plusAuto.ts'
import { fakeFetch } from './helpers.ts'

const article = readFileSync(new URL('./fixtures/ps-plus-essential-nov-2026.html', import.meta.url), 'utf8')
const URL_NOV = 'https://www.pushsquare.com/news/2026/10/ps-plus-essential-games-for-november-2026-announced'
const list = `<a href="news/2026/10/ps-plus-essential-games-for-november-2026-announced">x</a><a href="news/2026/10/ps-plus-essential-games-for-november-2026-announced#comments">x</a><a href="news/2026/10/ps-plus-extra-game-removals-for-november-2026-confirmed">no</a>`

test('parser: month, claim window (ends the day before the next lineup) and game names', () => {
  assert.deepEqual(parsePlusEssential(article), { month: '2026-11', from: '2026-11-03', until: '2026-11-30', games: [{ name: 'Dead Island 2' }, { name: 'Tomb Raider 4-6 Remastered' }, { name: 'Monster Train 2' }] })
  assert.equal(parsePlusEssential('<html><h1>Something else</h1></html>'), null)
  assert.equal(parsePlusEssential(article.replace(/<ul>.*?<\/ul>/s, '')), null, 'no games means no lineup')
  // December lineup rolls the year: "rotated out ... on 5th January" ends 4 Jan next year.
  const dec = article.replace('November 2026 Announced', 'December 2026 Announced').replace('on 1st December', 'on 5th January').replace('3rd November 2026', '1st December 2026')
  assert.equal(parsePlusEssential(dec)?.until, '2027-01-04')
})

test('parser: the October wording ("starting Tuesday 6th October ... running until 2nd November", no year) parses too', () => {
  const oct = readFileSync(new URL('./fixtures/ps-plus-essential-oct-2026.html', import.meta.url), 'utf8')
  assert.deepEqual(parsePlusEssential(oct), { month: '2026-10', from: '2026-10-06', until: '2026-11-02', games: [{ name: 'F1 25' }, { name: 'Hunt: Showdown 1896' }, { name: 'Earth Defense Force: World Brothers 2' }] })
})

test('links: only monthly announcements, once each', () => {
  assert.deepEqual(announcementLinks(list), [URL_NOV])
})

test('fetchPlus stores a month once; a failure keeps what is stored; manual override wins in the export', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({ 'https://www.pushsquare.com/tags/ps-plus': list, [URL_NOV]: article })
  assert.equal(await fetchPlus(db, fetchFn), 1)
  assert.equal(await fetchPlus(db, fetchFn), 0)
  assert.equal(storedPlusMonths(db).length, 1)
  const logs: string[] = []
  assert.equal(await fetchPlus(db, fakeFetch({ 'https://www.pushsquare.com/tags/ps-plus': { status: 500 } }), (m) => logs.push(m)), 0)
  assert.ok(logs.length && storedPlusMonths(db).length === 1)
  const dir = mkdtempSync(join(tmpdir(), 'feed-'))
  exportStatic(db, dir)
  const out = JSON.parse(readFileSync(join(dir, 'v1', 'plus.json'), 'utf8'))
  assert.equal(out.months[0].month, '2026-11')
  assert.equal(out.months[0].games.length, 3)
})

test('lineup covers are resolved by exact title (roman numerals match digits) and added at export', async () => {
  const { openDb } = await import('../src/db.ts')
  const { resolvePlusCovers, withPlusCovers, plusTitleKey } = await import('../src/plusAuto.ts')
  assert.equal(plusTitleKey('Tomb Raider IV-VI Remastered'), plusTitleKey('Tomb Raider 4-6 Remastered'))
  const db = openDb(':memory:')
  const month = { month: '2026-11', from: '2026-11-04', until: '2026-12-01', games: [{ name: 'Tomb Raider 4-6 Remastered' }, { name: 'Mystery Game' }, { name: 'Has One', coverId: 'abcd1' }] }
  db.prepare('INSERT INTO plus_months (month, data, fetched_at) VALUES (?, ?, ?)').run(month.month, JSON.stringify(month), new Date().toISOString())
  const asked: string[] = []
  const igdb = {
    async query(endpoint: string, body: string) {
      asked.push(body)
      if (endpoint === 'platforms') return [{ id: 167 }]
      if (body.includes('Tomb Raider')) return [{ name: 'Tomb Raider: Legend', cover: { image_id: 'wrong1' } }, { name: 'Tomb Raider IV-VI Remastered', cover: { image_id: 'co9abc' } }]
      return [{ name: 'Something Else', cover: { image_id: 'nope1' } }]
    },
  } as never
  assert.equal(await resolvePlusCovers(db, igdb), 1)
  const out = withPlusCovers(db, [month])[0]!.games
  assert.deepEqual(out.map((g) => g.coverId), ['co9abc', undefined, 'abcd1'])
  const before = asked.length
  await resolvePlusCovers(db, igdb) // answers are remembered
  assert.equal(asked.length, before)
})

test('a bundle IGDB lists only as separate games gets no cover: a cover must match the exact product', async () => {
  const { openDb } = await import('../src/db.ts')
  const { resolvePlusCovers, withPlusCovers } = await import('../src/plusAuto.ts')
  const db = openDb(':memory:')
  const month = { month: '2026-11', from: '2026-11-04', until: '2026-12-01', games: [{ name: 'Tomb Raider 4-6 Remastered' }] }
  db.prepare('INSERT INTO plus_months (month, data, fetched_at) VALUES (?, ?, ?)').run(month.month, JSON.stringify(month), new Date().toISOString())
  const igdb = { async query(endpoint: string) { return endpoint === 'platforms' ? [{ id: 167 }] : [{ name: 'Tomb Raider: The Last Revelation', cover: { image_id: 'co9fnl' } }] } } as never
  assert.equal(await resolvePlusCovers(db, igdb), 0)
  assert.equal(withPlusCovers(db, [month])[0]!.games[0]!.coverId, undefined)
})

test('plusMissingCovers lists every lineup game left without art, so the Feed job can flag it', async () => {
  const { openDb } = await import('../src/db.ts')
  const { plusMissingCovers } = await import('../src/plusAuto.ts')
  const db = openDb(':memory:')
  const month = { month: '2026-11', from: '2026-11-04', until: '2026-12-01', games: [{ name: 'Tomb Raider 4-6 Remastered' }, { name: 'Has One', coverId: 'abcd1' }] }
  db.prepare('INSERT INTO plus_months (month, data, fetched_at) VALUES (?, ?, ?)').run(month.month, JSON.stringify(month), new Date().toISOString())
  assert.deepEqual(plusMissingCovers(db), ['2026-11 Tomb Raider 4-6 Remastered'])
  db.prepare('INSERT INTO plus_covers (name, cover_id, checked_at) VALUES (?, ?, ?)').run('Tomb Raider 4-6 Remastered', 'co1abc', new Date().toISOString())
  assert.deepEqual(plusMissingCovers(db), [])
})

test('bug-psplus-games-missing-covers: IGDB spellings, PS4-only listings and number runs still match the exact title', async () => {
  const { openDb } = await import('../src/db.ts')
  const { resolvePlusCovers, withPlusCovers, plusTitleKey, plusSearchVariants } = await import('../src/plusAuto.ts')
  assert.equal(plusTitleKey('Tomb Raider IV•V•VI Remastered'), plusTitleKey('Tomb Raider 4-6 Remastered'))
  assert.equal(plusTitleKey('Tony Hawk’s Pro Skater 3 + 4'), plusTitleKey('Tony Hawk\'s Pro Skater 3+4'))
  assert.notEqual(plusTitleKey('Tony Hawk’s Pro Skater 3 + 4'), plusTitleKey('Tony Hawk’s Pro Skater 3'))
  assert.ok(plusSearchVariants('Tony Hawk’s Pro Skater 3 + 4').includes("Tony Hawk's Pro Skater 3+4"))
  const db = openDb(':memory:')
  const month = { month: '2026-12', from: '2026-12-01', until: '2027-01-04', games: [{ name: 'Tony Hawk’s Pro Skater 3 + 4' }, { name: 'Amnesia: The Bunker' }, { name: 'Tomb Raider 4-6 Remastered' }] }
  db.prepare('INSERT INTO plus_months (month, data, fetched_at) VALUES (?, ?, ?)').run(month.month, JSON.stringify(month), new Date().toISOString())
  const igdb = {
    async query(endpoint: string, body: string) {
      if (endpoint === 'platforms') return [{ id: body.includes('"ps5"') ? 167 : 48 }]
      const ps5 = body.includes('(167)')
      if (body.includes('search "Tony Hawk\'s Pro Skater 3+4"') && ps5) return [{ name: 'Tony Hawk\'s Pro Skater 3+4', cover: { image_id: 'co9hou' } }]
      if (body.includes('Tony Hawk')) return ps5 ? [{ name: 'Tony Hawk\'s Pro Skater 3 + 4: Digital Deluxe Edition', cover: { image_id: 'co9hxo' } }] : []
      if (body.includes('Amnesia')) return ps5 ? [] : [{ name: 'Amnesia: The Bunker', cover: { image_id: 'co5us3' } }]
      if (body.includes('Tomb Raider')) return ps5 ? [{ name: 'Tomb Raider IV•V•VI Remastered', cover: { image_id: 'co8xtf' } }] : []
      return []
    },
  } as never
  assert.equal(await resolvePlusCovers(db, igdb), 3)
  assert.deepEqual(withPlusCovers(db, [month])[0]!.games.map((g) => g.coverId), ['co9hou', 'co5us3', 'co8xtf'])
})

test('bug-psplus-games-missing-covers: the quality check fails with the names of lineup games that have no cover anywhere', async () => {
  const { mkdtempSync, mkdirSync, writeFileSync } = await import('node:fs')
  const { tmpdir } = await import('node:os')
  const { join } = await import('node:path')
  const { plusCoverProblems } = await import('../src/quality.ts')
  const root = mkdtempSync(join(tmpdir(), 'plus-'))
  mkdirSync(join(root, 'v1'))
  writeFileSync(join(root, 'v1', 'plus.json'), JSON.stringify({ version: 1, months: [{ month: '2026-12', from: '2026-12-01', until: '2027-01-04', games: [{ name: 'Amnesia: The Bunker' }, { name: 'Has One', coverId: 'abcd1' }, { name: 'In The Index' }] }] }))
  const index = join(root, 'index.json')
  writeFileSync(index, JSON.stringify({ games: [{ n: 'In the Index', c: 'cov123' }] }))
  assert.deepEqual(plusCoverProblems(root, index), ['PS Plus games with no cover art: 2026-12 Amnesia: The Bunker'])
})

test('bug-psplus-games-missing-covers: a no-cover answer from before the lookup was revised is asked again', async () => {
  const { openDb } = await import('../src/db.ts')
  const { resolvePlusCovers } = await import('../src/plusAuto.ts')
  const db = openDb(':memory:')
  const month = { month: '2026-12', from: '2026-12-01', until: '2027-01-04', games: [{ name: 'Amnesia: The Bunker' }] }
  db.prepare('INSERT INTO plus_months (month, data, fetched_at) VALUES (?, ?, ?)').run(month.month, JSON.stringify(month), new Date().toISOString())
  db.prepare('INSERT INTO plus_covers (name, cover_id, checked_at) VALUES (?, ?, ?)').run('Amnesia: The Bunker', null, '2026-12-07T10:00:00Z')
  let asked = 0
  const igdb = { async query(endpoint: string) { if (endpoint === 'platforms') return [{ id: 1 }]; asked++; return [{ name: 'Amnesia: The Bunker', cover: { image_id: 'co5us3' } }] } } as never
  assert.equal(await resolvePlusCovers(db, igdb), 1)
  assert.ok(asked > 0)
})

test('bug-212: a lineup game IGDB lists only on PS4 is found by id, registered as a game, and a lineup game with no game fails the guard', async () => {
  const { openDb } = await import('../src/db.ts')
  const { resolvePlusCovers, plusGamesToRegister, plusTitleKey } = await import('../src/plusAuto.ts')
  const { plusGameProblems, plusGameGaps } = await import('../src/quality.ts')
  const { mkdirSync, writeFileSync } = await import('node:fs')
  const db = openDb(':memory:')
  const month = { month: '2026-12', from: '2026-12-01', until: '2027-01-04', games: [{ name: 'Amnesia: The Bunker' }, { name: 'Dead Island 2' }] }
  db.prepare('INSERT INTO plus_months (month, data, fetched_at) VALUES (?, ?, ?)').run(month.month, JSON.stringify(month), new Date().toISOString())
  const igdb = { async query(endpoint: string, body: string) {
    if (endpoint === 'platforms') return [{ id: body.includes('"ps5"') ? 167 : 48 }]
    if (!body.includes('= (48)')) return []
    return [{ id: body.includes('Amnesia') ? 55555 : 7329, name: body.includes('Amnesia') ? 'Amnesia: The Bunker' : 'Dead Island 2', cover: { image_id: 'co5us3' } }]
  } } as never
  await resolvePlusCovers(db, igdb)
  // Dead Island 2 is already a game row; the PS4-only one is not.
  db.prepare("INSERT INTO games (id, name, igdb_id, created_at) VALUES ('dead-island-2-7329', 'Dead Island 2', 7329, '2026-12-01')").run()
  assert.deepEqual(plusGamesToRegister(db), [{ name: 'Amnesia: The Bunker', igdbId: 55555 }])
  // The guard names a lineup game that is not in the feed index, or has no art or no release date.
  const root = mkdtempSync(join(tmpdir(), 'plusgames-'))
  mkdirSync(join(root, 'v1'), { recursive: true })
  writeFileSync(join(root, 'v1', 'plus.json'), JSON.stringify({ months: [month] }))
  writeFileSync(join(root, 'v1', 'index.json'), JSON.stringify({ games: [{ name: 'Dead Island 2', cover: {}, ps5Release: '2023-04-21' }] }))
  assert.deepEqual(plusGameProblems(root), ['PS Plus games with no game in the feed: 2026-12 Amnesia: The Bunker'])
  assert.deepEqual(plusGameProblems(root, new Set([plusTitleKey('Amnesia: The Bunker')])), [], 'a name IGDB cannot identify is skipped')
  writeFileSync(join(root, 'v1', 'index.json'), JSON.stringify({ games: [{ name: 'Dead Island 2', cover: {}, ps5Release: '2023-04-21' }, { name: 'Amnesia: The Bunker', cover: {}, ps5Release: '2023-06-06' }] }))
  assert.deepEqual(plusGameProblems(root), [])
  // A registered game with no art or date is a warning (a gap), never a failed Feed.
  writeFileSync(join(root, 'v1', 'index.json'), JSON.stringify({ games: [{ name: 'Dead Island 2', cover: {}, ps5Release: '2023-04-21' }, { name: 'Amnesia: The Bunker' }] }))
  assert.deepEqual(plusGameProblems(root), [])
  assert.deepEqual(plusGameGaps(root), ['2026-12 Amnesia: The Bunker (no art or release date)'])
})
