// bug-211 / news-archive-sitemaps: older press stories from an outlet's sitemap for games with under 3 stories.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { openDb } from '../src/db.ts'
import { runIngest, seedGames } from '../src/ingest/pipeline.ts'
import { readArchives, titleFromSlug, urlsOf, ARCHIVE_MAX_PER_GAME } from '../src/ingest/sitemapNews.ts'
import { clearRobotsCache } from '../src/http.ts'
import { fakeFetch } from './helpers.ts'

const day = (n: number) => new Date(Date.now() - n * 86400_000).toISOString()
const sitemap = (rows: [string, string][]) =>
  `<?xml version="1.0"?><urlset>${rows.map(([loc, at]) => `<url><loc>${loc}</loc><lastmod>${at}</lastmod></url>`).join('')}</urlset>`
const year = new Date().getUTCFullYear()
const PS = `https://www.pushsquare.com/sitemap.articles.${year}.xml`

const seed = (db: ReturnType<typeof openDb>) => {
  const t = new Date().toISOString()
  db.prepare("INSERT INTO games (id, name, igdb_id, created_at) VALUES ('god-of-war-ragnar-k-112875', 'God of War Ragnarök', 112875, ?)").run(t)
  db.prepare("INSERT INTO games (id, name, igdb_id, created_at) VALUES ('yotei', 'Ghost of Yotei', 317627, ?)").run(t)
}
const games = [
  { id: 'god-of-war-ragnar-k-112875', name: 'God of War Ragnarök' },
  { id: 'yotei', name: 'Ghost of Yotei' },
]
const newsOf = (db: ReturnType<typeof openDb>, id: string) => db.prepare('SELECT title, url, source_id FROM news WHERE game_id = ? ORDER BY published_at DESC').all(id) as { title: string; url: string; source_id: string }[]

test('urlsOf reads loc and lastmod of each entry', () => {
  assert.deepEqual(urlsOf(sitemap([['https://x.test/a', '2026-12-01T00:00:00+00:00']])), [{ loc: 'https://x.test/a', lastmod: '2026-12-01T00:00:00+00:00' }])
})

test('a title from a link restores the game name and the console names', () => {
  assert.equal(titleFromSlug('god-of-war-ragnarok-update-lands-on-ps5', { name: 'God of War Ragnarök' }), 'God of War Ragnarök update lands on PS5')
  assert.equal(titleFromSlug('ghost-of-yotei-legends-goes-free', { name: 'Ghost of Yotei' }), 'Ghost of Yotei legends goes free')
})

test('whole path: the sitemap fills a game with under 3 stories, skips old, deal and other-game links, and runs once a day', async () => {
  const db = openDb(':memory:')
  seed(db)
  const fetchFn = fakeFetch({
    [PS]: sitemap([
      [`https://www.pushsquare.com/news/${year}/12/god-of-war-ragnarok-gets-new-game-plus-update`, day(3)],
      [`https://www.pushsquare.com/features/god-of-war-ragnarok-a-tremendous-sequel`, day(10)],
      [`https://www.pushsquare.com/news/${year}/12/god-of-war-ragnarok-ps5-deal-drops-to-20`, day(2)],
      [`https://www.pushsquare.com/news/${year}/01/god-of-war-ragnarok-old-story`, day(200)],
      [`https://www.pushsquare.com/news/${year}/12/ghost-of-yotei-sells-3-million`, day(5)],
      [`https://www.pushsquare.com/news/${year}/12/something-else-entirely`, day(1)],
      [`https://www.pushsquare.com/tags/god-of-war-ragnarok`, day(1)],
    ]),
    'https://www.videogameschronicle.com/sitemap.xml': { status: 404 },
  })
  const first = await readArchives({ db, fetchFn }, games)
  assert.equal(first.added, 3)
  assert.deepEqual(newsOf(db, 'god-of-war-ragnar-k-112875').map((n) => n.title), ['God of War Ragnarök gets new game plus update', 'God of War Ragnarök a tremendous sequel'])
  assert.equal(newsOf(db, 'god-of-war-ragnar-k-112875')[0]?.source_id, 'pushsquare-news')
  assert.equal(newsOf(db, 'yotei').length, 1)
  assert.ok(first.errors.some((e) => e.sourceId === 'vgc-news-archive'), 'a missing outlet sitemap is reported, not fatal')
  const again = await readArchives({ db, fetchFn }, games)
  assert.equal(again.added, 0)
  assert.ok(again.skipped.includes('pushsquare-news-archive'), 'read once a day')
})

test('a game with 3 real stories is left alone, and at most N are added per game', async () => {
  const db = openDb(':memory:')
  seed(db)
  for (const i of [1, 2, 3]) db.prepare("INSERT INTO news (game_id, url, title, published_at, source_id) VALUES ('yotei', ?, ?, ?, 'x')").run(`https://e.test/${i}`, `Yotei news ${i}`, day(i))
  const many = Array.from({ length: 12 }, (_, i): [string, string] => [`https://www.pushsquare.com/news/${year}/12/god-of-war-ragnarok-story-${i}`, day(i + 1)])
  const fetchFn = fakeFetch({ [PS]: sitemap([...many, [`https://www.pushsquare.com/news/${year}/12/ghost-of-yotei-extra`, day(1)]]) })
  await readArchives({ db, fetchFn }, games)
  assert.equal(newsOf(db, 'yotei').length, 3)
  assert.equal(newsOf(db, 'god-of-war-ragnar-k-112875').length, ARCHIVE_MAX_PER_GAME)
})

test('a robots.txt that bars the sitemap stops the read', async () => {
  clearRobotsCache()
  const db = openDb(':memory:')
  seed(db)
  const fetchFn = fakeFetch({
    'https://www.pushsquare.com/robots.txt': 'User-agent: *\nDisallow: /sitemap.articles',
    [PS]: sitemap([[`https://www.pushsquare.com/news/${year}/12/ghost-of-yotei-sells-3-million`, day(2)]]),
  })
  const r = await readArchives({ db, fetchFn }, games)
  assert.equal(r.added, 0)
  assert.ok(r.errors.some((e) => /robots/.test(e.error)))
  clearRobotsCache()
})

test('runIngest runs the archive pass (not on hot runs) and reports it', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({ [PS]: sitemap([[`https://www.pushsquare.com/news/${year}/12/dawnwalker-gets-patch`, day(1)]]) })
  await seedGames({ db, fetchFn, igdb: null })
  await runIngest({ db, fetchFn, igdb: null }, { force: true })
  assert.ok(db.prepare("SELECT 1 FROM source_state WHERE source_id = 'pushsquare-news-archive'").get(), 'archive state recorded')
  const hotDb = openDb(':memory:')
  await seedGames({ db: hotDb, fetchFn, igdb: null })
  await runIngest({ db: hotDb, fetchFn, igdb: null }, { force: true, hot: true })
  assert.ok(!hotDb.prepare("SELECT 1 FROM source_state WHERE source_id = 'pushsquare-news-archive'").get(), 'hot runs skip it')
})
