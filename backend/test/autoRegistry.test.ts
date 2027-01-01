import test from 'node:test'
import { checkOneGame } from '../src/ingest/checkOne.ts'
import assert from 'node:assert/strict'
import { buildAutoRegistry, nameKey, steamAppIdFromUrl } from '../src/ingest/autoRegistry.ts'

const info = new Map([
  [1, { links: { patchNotes: 'https://store.steampowered.com/news/app/111' } }],
  [2, { links: { patchNotes: 'https://store.steampowered.com/news/app/222' } }],
  [3, { links: { patchNotes: 'https://example.com/notes' } }],
  [4, { links: { patchNotes: 'https://store.steampowered.com/news/app/444' } }],
  [5, { links: { patchNotes: 'https://store.steampowered.com/news/app/111' } }],
  [6, { links: { patchNotes: 'https://store.steampowered.com/news/app/666' } }],
])
const index = [
  { i: 1, n: 'Alpha', d: '2025-01-01' },
  { i: 2, n: 'Hand Game', d: '2025-01-01' },
  { i: 3, n: 'No Steam', d: '2025-01-01' },
  { i: 4, n: 'Future', d: '2027-01-01' },
  { i: 5, n: 'Alpha Twin', d: '2025-01-01' },
  { i: 6, n: 'Port', d: '2025-01-01', p: 'Sony Interactive Entertainment' },
]

test('auto registry: hand wins, unreleased and Steam-less skipped, duplicates dropped, Sony ports flagged', () => {
  const r = buildAutoRegistry(index, info, new Set([2]), new Set(), '2026-11-09')
  assert.deepEqual(r.games.map((g) => g.id), ['alpha-1', 'port-6'])
  assert.deepEqual(r.skipped, { handRegistered: 1, notReleased: 1, noSteam: 1, duplicateApp: 1 })
  assert.equal(r.games[1]!.steamIsPcPort, true)
  assert.equal(r.games[0]!.steamIsPcPort, undefined)
  assert.ok(r.games[0]!.sources[0]!.id.endsWith('-steam'))
  assert.equal(r.games[0]!.sources[0]!.url, 'https://store.steampowered.com/feeds/news/app/111/')
})

test('a hand game with no IGDB id and no Steam source is matched by name, so it gets no auto twin', () => {
  const r = buildAutoRegistry([{ i: 9, n: 'ASTRO BOT™', d: '2024-09-06' }, { i: 1, n: 'Alpha', d: '2025-01-01' }], new Map([[9, { links: { patchNotes: 'https://store.steampowered.com/news/app/999' } }], [1, { links: { patchNotes: 'https://store.steampowered.com/news/app/111' } }]]), new Set(), new Set(), '2026-11-11', new Set([nameKey('Astro Bot')]))
  assert.deepEqual(r.games.map((g) => g.id), ['alpha-1'])
  assert.equal(r.skipped.handRegistered, 1)
})

test('steamAppIdFromUrl reads store and news urls', () => {
  assert.equal(steamAppIdFromUrl('https://store.steampowered.com/app/3751260/Foo'), '3751260')
  assert.equal(steamAppIdFromUrl('https://example.com/app/1'), undefined)
})

import { mkdtempSync, readdirSync, readFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { openDb } from '../src/db.ts'
import { exportStatic } from '../src/export.ts'
import { runIngest, seedGames } from '../src/ingest/pipeline.ts'
import { seedAutoGames, type AutoGame } from '../src/ingest/autoRegistry.ts'
import { looseDateProblems } from '../src/quality.ts'
import { registry } from '../src/registry.ts'
import * as store from '../src/store.ts'
import { fakeFetch, steamNews } from './helpers.ts'

const auto = (id: string, app: number, extra: Partial<AutoGame> = {}): AutoGame => ({
  id, steamAppId: app, name: id, igdbId: Number(id.replace(/\D/g, '')) || 1, ps5TitleIds: [], ps5Release: '2024-01-01',
  sources: [{ id: `auto-${app}-steam`, kind: 'steamNews', url: `https://store.steampowered.com/feeds/news/app/${app}/`, platforms: ['pc'], trust: 'official', fetch: 'auto', ps5Signal: 'explicit' }],
  ...extra,
})

test('auto games: polled in a slice, published only once they have a release, never over a hand game', async () => {
  const db = openDb(':memory:')
  const recent = new Date(Date.now() - 3600_000 * 5).toISOString()
  const fetchFn = fakeFetch({
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=111': steamNews([{ gid: 'a1', title: 'Patch 1.2', date: recent, contents: 'Patch 1.2 is live.[list][*]Fixed a crash[/list]', tags: ['patchnotes'] }]),
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=333': steamNews([{ gid: 'c1', title: 'Patch 2.0', date: recent, contents: 'PC patch.[list][*]Fixed shaders[/list]', tags: ['patchnotes'] }]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  // A hand game's id is never taken over by an auto entry.
  assert.equal(store.upsertAutoGame(db, { id: 'dawnwalker', name: 'Impostor', steamAppId: 1 }), false)
  assert.equal(store.getGameRow(db, 'dawnwalker')!.name, 'The Blood of Dawnwalker')
  assert.deepEqual(seedAutoGames(db, [auto('alpha-1', 111), auto('quiet-2', 222), auto('port-3', 333, { steamIsPcPort: true })]), { written: 3, retired: 0 })

  // Slice of 2, never-polled first (by id), so alpha and port are polled; quiet waits for the next run.
  const s1 = await runIngest(deps, { autoSlice: 2 })
  assert.equal(s1.auto, 2)
  assert.ok(store.getGameRow(db, 'quiet-2')!.auto_polled_at == null)
  const alpha = store.getRelease(db, 'alpha-1@1.2')!
  assert.equal(alpha.platforms.find((p) => p.platform === 'ps5')?.verification, 'assumed')
  // A Sony PC port's Steam patch says nothing about PS5.
  assert.equal(store.getRelease(db, 'port-3@2.0')!.platforms.some((p) => p.platform === 'ps5'), false)

  // Next run rotates to the one not yet polled.
  const s2 = await runIngest(deps, { autoSlice: 1, force: true })
  assert.equal(s2.auto, 1)
  assert.ok(store.getGameRow(db, 'quiet-2')!.auto_polled_at != null)

  // Export: auto games with a release are in the index and have a game file, the quiet one is absent, and none has a news file.
  const out = mkdtempSync(join(tmpdir(), 'auto-export-'))
  exportStatic(db, out)
  const index = JSON.parse(readFileSync(join(out, 'v1', 'index.json'), 'utf8')).games.map((g: { id: string }) => g.id)
  assert.ok(index.includes('alpha-1') && index.includes('port-3') && index.includes('dawnwalker'))
  assert.ok(!index.includes('quiet-2'))
  const files = readdirSync(join(out, 'v1', 'games'))
  assert.ok(files.includes('alpha-1.json') && !files.includes('quiet-2.json'))
  assert.ok(!readdirSync(join(out, 'v1', 'news')).includes('alpha-1.json'))

  // A game that leaves the derived set (joined the hand registry, lost its Steam link) is retired: not polled, not exported,
  // history kept; listed again, it comes back.
  assert.deepEqual(seedAutoGames(db, [auto('quiet-2', 222), auto('port-3', 333, { steamIsPcPort: true })]), { written: 2, retired: 1 })
  assert.equal(store.getGameRow(db, 'alpha-1')!.auto, 2)
  assert.equal(store.nextAutoSlice(db, 10, new Set()).some((g) => g.id === 'alpha-1'), false)
  exportStatic(db, out)
  assert.ok(!readdirSync(join(out, 'v1', 'games')).includes('alpha-1.json'))
  assert.ok(store.getRelease(db, 'alpha-1@1.2'))
  assert.deepEqual(seedAutoGames(db, [auto('alpha-1', 111)]), { written: 1, retired: 2 })
  assert.equal(store.getGameRow(db, 'alpha-1')!.auto, 1)

  // Hot runs and backfills never touch the slice; a zero budget stops it before the first game.
  assert.equal((await runIngest(deps, { autoSlice: 5, hot: true })).auto, undefined)
  assert.equal((await runIngest(deps, { autoSlice: 5, force: true, autoBudgetMs: -1 })).autoStopped, true)
})

test('a game that joins the hand registry takes its IGDB id over from the auto row that held it', async () => {
  const db = openDb(':memory:')
  // The auto row came first, under the IGDB id the hand game now carries (Feed run 46516057479).
  const dawnIgdb = (await import('../src/registry.ts')).registry.games['dawnwalker']!.igdbId!
  store.upsertAutoGame(db, { id: `blood-of-dawnwalker-${dawnIgdb}`, name: 'The Blood of Dawnwalker', igdbId: dawnIgdb, steamAppId: 999 })
  const logs: string[] = []
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null, log: (m: string) => logs.push(m) })
  assert.equal(store.getGameRow(db, 'dawnwalker')!.igdb_id, dawnIgdb)
  const old = store.getGameRow(db, `blood-of-dawnwalker-${dawnIgdb}`)!
  assert.equal(old.auto, 2)
  assert.equal(old.igdb_id, null)
  assert.ok(logs.some((l) => l.includes(`took IGDB ${dawnIgdb} over`)))
  // A second run is quiet, and a hand row never gives its id away.
  logs.length = 0
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null, log: (m: string) => logs.push(m) })
  assert.equal(logs.length, 0)
  assert.equal(store.releaseIgdbIdFromAuto(db, dawnIgdb, 'someone-else'), 0)
})

test('a game promoted into the hand registry under its auto id stays in the feed', async () => {
  const db = openDb(':memory:')
  // blade-assault-207392 joined the hand registry under the id auto-onboarding gave it; the derived set then dropped it, the row
  // was retired (auto = 2) and the export left it out from 22 Nov 2026 (with Peace Walker and Horizon Zero Dawn Remastered).
  const id = 'blade-assault-207392'
  const igdbId = (await import('../src/registry.ts')).registry.games[id]!.igdbId!
  store.upsertAutoGame(db, { id, name: 'Blade Assault', igdbId, steamAppId: 1367300 })
  assert.equal(seedAutoGames(db, []).retired, 1)
  assert.equal(store.getGameRow(db, id)!.auto, 2)
  const logs: string[] = []
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null, log: (m: string) => logs.push(m) })
  assert.equal(store.getGameRow(db, id)!.auto, 0)
  assert.ok(logs.includes(`${id}: hand registry took over its auto row`))
  // The next derivation neither retires it again nor takes it back, and a second run is quiet.
  assert.equal(seedAutoGames(db, []).retired, 0)
  assert.equal(store.upsertAutoGame(db, { id, name: 'Blade Assault', igdbId, steamAppId: 1367300 }), false)
  logs.length = 0
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null, log: (m: string) => logs.push(m) })
  assert.equal(logs.filter((l) => l.startsWith(id)).length, 0)
})

test('a game IGDB does not link to Steam gets the Steam page a person confirmed in steam-links.json', () => {
  // 416447 (PuckOFF: Reloaded) is in steam-links.json; 77 is not.
  const r = buildAutoRegistry([{ i: 416447, n: 'PuckOFF: Reloaded', d: '2026-10-01' }, { i: 77, n: 'Nothing Linked', d: '2026-10-01' }], new Map(), new Set(), new Set(), '2026-12-02')
  assert.deepEqual(r.games.map((g) => [g.igdbId, g.steamAppId]), [[416447, 1765990]])
  assert.equal(r.skipped.noSteam, 1)
})

test('an index game with no PS5 date is derived like a released one; only a date still ahead keeps it out', () => {
  const info = new Map([[1, { links: { patchNotes: 'https://store.steampowered.com/news/app/101' } }], [2, { links: { patchNotes: 'https://store.steampowered.com/news/app/102' } }], [3, { links: { patchNotes: 'https://store.steampowered.com/news/app/103' } }]])
  const r = buildAutoRegistry([{ i: 1, n: 'No Date', d: null }, { i: 2, n: 'Dated', d: '2026-01-01' }, { i: 3, n: 'Ahead', d: '2027-01-01' }], info, new Set(), new Set(), '2026-12-02')
  assert.deepEqual(r.games.map((g) => g.igdbId), [1, 2])
  assert.equal(r.skipped.notReleased, 1)
})

test('a game IGDB renames keeps its id and takes the new name; the unique IGDB id is never hit (15 Dec index rebuild)', () => {
  const db = openDb(':memory:')
  seedAutoGames(db, [auto('old-name-400', 400)])
  // The slug carries the name, so the rebuilt index derives a new id for the same IGDB id.
  const renamed = auto('new-name-400', 401, { igdbId: 400, name: 'New name' })
  assert.deepEqual(seedAutoGames(db, [renamed]), { written: 1, retired: 0 })
  assert.equal(store.getGameRow(db, 'old-name-400')!.name, 'New name')
  assert.equal(store.getGameRow(db, 'new-name-400'), undefined)
})

test('an auto entry whose IGDB id a hand game holds under another id is skipped, not written', () => {
  const db = openDb(':memory:')
  store.upsertGame(db, { id: 'hand-game', name: 'Hand game', igdbId: 500 })
  const dup = auto('hand-game-copy-500', 501, { igdbId: 500 })
  assert.deepEqual(seedAutoGames(db, [dup]), { written: 0, retired: 0 })
  assert.equal(store.getGameRow(db, 'hand-game-copy-500'), undefined)
})

test('bug-195: a popular-list auto game keeps its Steam news, including news-only posts it had already seen; any other auto game keeps none', async () => {
  const handIds = new Set(Object.values(registry.games).map((g) => g.igdbId))
  const popularId = (JSON.parse(readFileSync(new URL('../scripts/ps5-coverage-top300.json', import.meta.url), 'utf8')) as { ids: number[] }).ids.find((id) => !handIds.has(id))!
  const db = openDb(':memory:')
  const recent = new Date(Date.now() - 3600_000 * 5).toISOString()
  const post = { gid: 'n1', title: 'Community spotlight: our new trailer', date: recent, contents: 'Come and watch the new trailer.', tags: ['announcement'] }
  const fetchFn = fakeFetch({
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=111': steamNews([post]),
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=222': steamNews([post]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  seedAutoGames(db, [auto('pop-1', 111, { igdbId: popularId }), auto('obscure-2', 222, { igdbId: 999999999 })])
  // The post was already read once before the rule (marked seen, no news row): the next read still stores it for the popular game.
  store.markSeen(db, 'auto-111-steam', 'n1', null)
  store.markSeen(db, 'auto-222-steam', 'n1', null)
  await runIngest(deps, { autoSlice: 5, force: true })
  assert.equal(store.newsOf(db, 'pop-1').length, 1)
  assert.equal(store.newsOf(db, 'obscure-2').length, 0)
  const out = mkdtempSync(join(tmpdir(), 'auto-news-'))
  exportStatic(db, out)
  const news = readdirSync(join(out, 'v1', 'news'))
  assert.ok(news.includes('pop-1.json') && !news.includes('obscure-2.json'))
})

test('bug-308: a date known only to a year or quarter is never a launch day, even once its last day has passed', async () => {
  const today = new Date().toISOString().slice(0, 10)
  const yesterday = new Date(Date.now() - 86400e3).toISOString().slice(0, 10)
  const recent = `${yesterday}T12:00:00.000Z`
  // The index's own precision reaches the derived game.
  const index = [
    { i: 1, n: 'Year', d: yesterday, q: 'year' }, { i: 2, n: 'Quarter', d: yesterday, q: 'quarter' }, { i: 3, n: 'Exact', d: yesterday }, { i: 4, n: 'Stated', d: yesterday, q: 'month' },
  ]
  const info = new Map(index.map((g) => [g.i, { links: { patchNotes: `https://store.steampowered.com/news/app/${g.i}11` } }]))
  const { games } = buildAutoRegistry(index, info, new Set(), new Set(), today)
  assert.deepEqual(games.map((g) => g.ps5ReleasePrecision), ['year', 'quarter', undefined, 'month'])

  const db = openDb(':memory:')
  const post = (gid: string) => steamNews([{ gid, title: 'Version 1.2', date: recent, contents: 'Version 1.2 is live.[list][*]Fixed a crash[/list]', tags: ['patchnotes'] }])
  const deps = { db, igdb: null, fetchFn: fakeFetch(Object.fromEntries(index.map((g) => [`https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=${g.i}11`, post(`p${g.i}`)]))) }
  seedAutoGames(db, games)
  assert.deepEqual(games.map((g) => store.getGameRow(db, g.id)!.ps5_release_precision), ['year', 'quarter', 'day', 'month'])
  // One loosely dated game has a PS5 update a source reported: it is out, whatever the index says.
  const reported = store.upsertRelease(db, { gameId: 'stated-4', versionKey: '1.1', displayName: 'Update 1.1', kind: 'patch', kindBasis: 'inferred', announcedAt: new Date(Date.now() - 86400e3 * 3).toISOString(), notes: [], sourceId: 'press' })
  store.upsertPlatform(db, reported.id, 'ps5', { status: 'live', verification: 'reported' })

  await runIngest(deps, { autoSlice: 4 })
  const ps5 = (id: string) => store.getRelease(db, `${id}@1.2`)!.platforms.find((p) => p.platform === 'ps5')?.verification
  assert.equal(ps5('year-1'), undefined)
  assert.equal(ps5('quarter-2'), undefined)
  assert.equal(ps5('exact-3'), 'assumed')
  assert.equal(ps5('stated-4'), 'assumed')
  // Nor does the period's last day make the patch a day-one patch.
  assert.notEqual(store.getRelease(db, 'year-1@1.2')!.kind, 'dayOne')
  assert.equal(store.getRelease(db, 'exact-3@1.2')!.kind, 'dayOne')
})

test('bug-308: when the index withdraws a date, the stored one goes; a game the index never dated is untouched', () => {
  const db = openDb(':memory:')
  seedAutoGames(db, [auto('alpha-1', 111, { ps5Release: '2026-09-30', ps5ReleasePrecision: 'quarter' }), auto('beta-2', 222, { ps5Release: '2026-09-30' })])
  seedAutoGames(db, [auto('alpha-1', 111, { ps5Release: null, ps5ReleasePrecision: 'tbd' }), auto('beta-2', 222, { ps5Release: null })])
  assert.deepEqual([store.getGameRow(db, 'alpha-1')!.ps5_release, store.getGameRow(db, 'alpha-1')!.ps5_release_precision], [null, null])
  assert.equal(store.getGameRow(db, 'beta-2')!.ps5_release, '2026-09-30')
})

test('bug-308: assumed PS5 rows a loosely dated game already has are dropped, and the feed check fails on one', () => {
  const db = openDb(':memory:')
  seedAutoGames(db, [auto('year-1', 111, { ps5Release: '2022-12-31', ps5ReleasePrecision: 'year' }), auto('stated-2', 222, { ps5Release: '2022-12-31', ps5ReleasePrecision: 'year' }), auto('exact-3', 333, { ps5Release: '2022-12-31' }), auto('none-4', 444, { ps5Release: null })])
  const add = (game: string, v: string, verification: 'assumed' | 'reported') => {
    const r = store.upsertRelease(db, { gameId: game, versionKey: v, displayName: `Update ${v}`, kind: 'patch', kindBasis: 'inferred', announcedAt: '2023-04-12T00:00:00.000Z', notes: [], sourceId: 'steam' })
    store.upsertPlatform(db, r.id, 'pc', { status: 'live', verification: 'official' })
    store.upsertPlatform(db, r.id, 'ps5', { status: 'live', verification })
  }
  for (const g of ['year-1', 'stated-2', 'exact-3', 'none-4']) add(g, '1.1', 'assumed')
  add('stated-2', '1.2', 'reported')
  const files = () => ['year-1', 'stated-2', 'exact-3', 'none-4'].map((id) => ({ game: store.gameFromRow(store.getGameRow(db, id)!), releases: store.listReleases(db, [id], { limit: 10 }) }))
  assert.deepEqual(looseDateProblems(files()), ['year-1@1.1: assumed on PS5, but the game is dated only to a year'])
  assert.equal(store.dropAssumedPs5LooseDate(db), 1)
  assert.deepEqual(store.getRelease(db, 'year-1@1.1')!.platforms.map((p) => p.platform), ['pc'])
  assert.deepEqual(looseDateProblems(files()), [])
  assert.equal(store.dropAssumedPs5LooseDate(db), 0)
})

test('bug-308, bug-309: an ingest run drops assumed PS5 rows of a loosely dated game, after the ones whose notes name PS5 have turned official', async () => {
  const db = openDb(':memory:')
  seedAutoGames(db, [auto('named-1', 111, { ps5Release: '2022-12-31', ps5ReleasePrecision: 'year' }), auto('silent-2', 222, { ps5Release: '2022-12-31', ps5ReleasePrecision: 'year' })])
  for (const [id, text] of [['named-1', 'Fixed a crash that stopped PS5 players opening the map screen'], ['silent-2', 'Fixed a crash']] as const) {
    const r = store.upsertRelease(db, { gameId: id, versionKey: '1.1', displayName: 'Update 1.1', kind: 'patch', kindBasis: 'inferred', announcedAt: '2023-04-12T00:00:00.000Z', notes: [{ title: 'Fixes', items: [{ text }] }] as never, sourceId: 'steam' })
    store.upsertPlatform(db, r.id, 'pc', { status: 'live', verification: 'official' })
    store.upsertPlatform(db, r.id, 'ps5', { status: 'live', verification: 'assumed' })
  }
  await runIngest({ db, igdb: null, fetchFn: fakeFetch({}) }, {})
  const ps5 = (id: string) => store.getRelease(db, `${id}@1.1`)!.platforms.find((p) => p.platform === 'ps5')?.verification
  assert.deepEqual([ps5('named-1'), ps5('silent-2')], ['official', undefined])
})

test('bug-309: a launching derived game gets its patch on a full poll and no news rows; once a player adds it, its news is kept', async () => {
  const day = (n: number) => new Date(Date.now() + n * 86400e3).toISOString().slice(0, 10)
  const db = openDb(':memory:')
  seedAutoGames(db, [auto('launching-1', 111, { ps5Release: day(0) }), auto('quiet-2', 222, { ps5Release: '2024-01-01' })])
  const posts = (k: string) => [
    { gid: `${k}a`, title: 'Version 1.2', date: new Date(Date.now() - 3600e3).toISOString(), contents: 'Version 1.2 is live.[list][*]Fixed a crash[/list]', tags: ['patchnotes'] },
    { gid: `${k}b`, title: 'Meet the team behind the music', date: new Date(Date.now() - 7200e3).toISOString(), contents: 'An interview.' },
  ]
  const url = (id: string) => `https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=${store.getGameRow(db, id)!.steam_app_id}`
  const deps = { db, igdb: null, fetchFn: fakeFetch({ [url('launching-1')]: steamNews(posts('l')), [url('quiet-2')]: steamNews(posts('q')) }) }
  const news = (id: string) => (db.prepare('SELECT COUNT(*) n FROM news WHERE game_id = ?').get(id) as { n: number }).n
  await runIngest(deps, {})
  assert.ok(store.getRelease(db, 'launching-1@1.2'))
  assert.equal(news('launching-1'), 0)

  // Added from search: the read the relay asks for (checkOne.ts), for a game in its launch week and for one that is not.
  for (const [id, igdbId] of [['launching-1', 1], ['quiet-2', 2]] as const) {
    await checkOneGame(deps, igdbId)
    assert.ok(store.getRelease(db, `${id}@1.2`), id)
    assert.equal(news(id), 1, id)
  }
  // And later full polls in its launch week go on storing its news.
  deps.fetchFn = fakeFetch({ [url('launching-1')]: steamNews([{ gid: 'lc', title: 'A look at the art of the harbour', date: new Date().toISOString(), contents: 'Art.' }, ...posts('l')]) })
  await runIngest(deps, { force: true })
  assert.equal(news('launching-1'), 2)
})
