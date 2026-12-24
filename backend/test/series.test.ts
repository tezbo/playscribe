// s-news-quiet-02-series-feed: "From the series" stories in a game's news file.
import assert from 'node:assert/strict'
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { openDb } from '../src/db.ts'
import { exportStatic } from '../src/export.ts'
import { seedGames } from '../src/ingest/pipeline.ts'
import { isUmbrella, SERIES_MAX } from '../src/series.ts'
import { addNews, upsertAutoGame } from '../src/store.ts'
import { fakeFetch } from './helpers.ts'

const day = (n: number) => new Date(Date.now() - n * 86400_000).toISOString()
const shards = (out: string, games: Record<number, { id: string; name: string }[]>) => {
  const dir = join(out, 'v1', 'info')
  mkdirSync(dir, { recursive: true })
  const by: Record<number, Record<string, unknown>> = {}
  for (const [igdb, series] of Object.entries(games)) (by[Number(igdb) % 100] ??= {})[igdb] = { series }
  for (const [n, g] of Object.entries(by)) writeFileSync(join(dir, `${n}.json`), JSON.stringify({ games: g }))
}
const news = (out: string, id: string) => JSON.parse(readFileSync(join(out, 'v1', 'news', `${id}.json`), 'utf8'))

test('umbrella brands are matched by exact name, so a narrower series that starts with one stays', () => {
  assert.ok(isUmbrella('Marvel') && isUmbrella('Toy Story') && isUmbrella('Star Wars'))
  assert.ok(isUmbrella('Tom Clancy’s') && isUmbrella('Tom Clancy'))
  assert.ok(!isUmbrella("Marvel's Spider-Man") && !isUmbrella('Star Wars Jedi'))
})

test('whole path: Black Ops 7 gets Call of Duty stories, Yotei gets Tsushima stories and not the bare word, Guardians gets nothing from Marvel', async () => {
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  // Two plain games sharing only the Marvel umbrella, with news files through the PS Plus lineup rule.
  const t = new Date().toISOString()
  upsertAutoGame(db, { id: 'guardians-999010', name: 'Guardians of the Galaxy', igdbId: 999010, steamAppId: 1, ps5Release: null })
  upsertAutoGame(db, { id: 'marvel-sibling-999011', name: 'Marvel Sibling', igdbId: 999011, steamAppId: 2, ps5Release: null })
  for (const [n, id] of [['Guardians of the Galaxy', 999010], ['Marvel Sibling', 999011]] as const) db.prepare('INSERT INTO plus_covers (name, cover_id, igdb_id, checked_at) VALUES (?, ?, ?, ?)').run(n, 'co1', id, t)
  const add = (game: string, url: string, title: string, at: string, src = 'pushsquare-news') => addNews(db, game, { url, title, publishedAt: at, sourceId: src })
  add('cod-mw4', 'https://e.test/mw4-1', 'Modern Warfare 4 adds a new map', day(2))
  add('cod-mw4', 'https://e.test/mw4-deal', 'Modern Warfare 4 deal: 20% off at Amazon', day(1))
  add('cod-mw4', 'https://e.test/mw4-old', 'Modern Warfare 4 old story', day(90))
  add('cod-bo7', 'https://e.test/bo7-own', 'Black Ops 7 own story', day(3))
  add('ghost-of-tsushima', 'https://e.test/tsu-1', 'Ghost of Tsushima anime gets a trailer', day(4))
  add('marvel-sibling-999011', 'https://e.test/marvel-1', 'Marvel Sibling gets a sequel', day(1))
  add('gta-vi', 'https://e.test/ghost-word', 'A ghost story about GTA', day(1))
  const out = mkdtempSync(join(tmpdir(), 'ps-'))
  shards(out, {
    348220: [{ id: 'c1', name: 'Call of Duty' }, { id: 'f2', name: 'Call of Duty: Black Ops' }], // Black Ops 7
    302156: [{ id: 'f2', name: 'Call of Duty: Black Ops' }], // Black Ops 6: no stories, so the narrow series has nothing
    403310: [{ id: 'c1', name: 'Call of Duty' }], // Modern Warfare 4
    317627: [{ id: 'f3', name: 'Ghost' }], // Yotei
    75235: [{ id: 'f3', name: 'Ghost' }], // Tsushima
    52189: [{ id: 'f9', name: 'Grand Theft Auto' }],
    999010: [{ id: 'f5', name: 'Marvel' }],
    999011: [{ id: 'f5', name: 'Marvel' }],
  })
  exportStatic(db, out)
  const bo7 = news(out, 'cod-bo7')
  assert.equal(bo7.series.name, 'Call of Duty')
  assert.deepEqual(bo7.series.items.map((i: { url: string }) => i.url), ['https://e.test/mw4-1'], 'recent, not a deal, not the old one, not its own')
  assert.equal(bo7.series.items[0].gameName, 'Call of Duty: Modern Warfare 4')
  assert.equal(bo7.series.items[0].gameId, 'cod-mw4')
  assert.equal(bo7.series.items[0].verification, 'reported')
  const yotei = news(out, 'yotei')
  assert.deepEqual(yotei.series.items.map((i: { gameId: string }) => i.gameId), ['ghost-of-tsushima'])
  assert.equal(yotei.series.name, 'Ghost')
  assert.equal(news(out, 'guardians-999010').series, undefined, 'Marvel is an umbrella: no series stories')
  assert.equal(news(out, 'cod-mw4').series?.items.some((i: { url: string }) => i.url.includes('bo7')), true, 'a game gets its siblings stories too')
})

test('with no info shards there are no series stories, and the cap is respected', async () => {
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  for (let i = 0; i < 30; i++) addNews(db, 'cod-mw4', { url: `https://e.test/${i}`, title: `Modern Warfare 4 story ${i}`, publishedAt: day(1 + i), sourceId: 'pushsquare-news' })
  const none = mkdtempSync(join(tmpdir(), 'ps-'))
  exportStatic(db, none)
  assert.equal(news(none, 'cod-bo7').series, undefined)
  const out = mkdtempSync(join(tmpdir(), 'ps-'))
  shards(out, { 348220: [{ id: 'c1', name: 'Call of Duty' }], 403310: [{ id: 'c1', name: 'Call of Duty' }] })
  exportStatic(db, out)
  assert.equal(news(out, 'cod-bo7').series.items.length, SERIES_MAX)
})
