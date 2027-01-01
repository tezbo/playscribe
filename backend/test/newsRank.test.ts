// bug-211: deal stories sink below real news.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { isDealStory, rankNews } from '../src/newsRank.ts'

test('a deal or shopping headline is a deal; an update, trailer or date headline with a shopping word is not', () => {
  for (const t of ['Ghost of Yōtei Drops to $49 in Amazon Black Friday Sale', 'Where to Pre-Order God of War Ragnarok', 'Save 20% on Hades 2 This Weekend', 'PS5 Game Deals This Week'])
    assert.equal(isDealStory(t), true, t)
  for (const t of ['God of War Laufey Release Date Revealed, Pre-Orders Open', 'Ghost of Yōtei Update 1.10 Adds New Game Plus', 'Hades 2 Gets a New Trailer', 'Square Enix sales boost'])
    assert.equal(isDealStory(t), false, t)
})

test('rankNews keeps deals only as filler: dropped once three real stories exist, shown last otherwise', () => {
  const s = (title: string) => ({ title })
  const items = [s('Deal: 50% off Hades 2'), s('Hades 2 Update 1.2'), s('Hades 2 Gets a Trailer'), s('Hades 2 on sale now'), s('Hades 2 Release Date Set')]
  assert.deepEqual(rankNews(items).map((i) => i.title), ['Hades 2 Update 1.2', 'Hades 2 Gets a Trailer', 'Hades 2 Release Date Set'])
  assert.deepEqual(rankNews(items.slice(0, 2)).map((i) => i.title), ['Hades 2 Update 1.2', 'Deal: 50% off Hades 2'])
})

// data-persona-games-sweep-08: 39 press headlines in 22 games showed "&#039;" and "&#8217;" in the News list ("Gran Turismo 7&#039;s Free PS5 Update").
test('news titles are shown with their entities decoded, new rows and rows stored before the fix', async () => {
  const { openDb } = await import('../src/db.ts')
  const { addNews, newsOf, upsertAutoGame } = await import('../src/store.ts')
  const db = openDb(':memory:')
  upsertAutoGame(db, { id: 'g-1', name: 'G', igdbId: 1, steamAppId: 1, ps5Release: null })
  addNews(db, 'g-1', { url: 'https://e.test/1', title: 'Gran Turismo 7&#039;s Free PS5 Update Adds Family Mode', publishedAt: '2026-12-05T00:00:00.000Z', sourceId: 'pushsquare-news' })
  db.prepare('INSERT INTO news (game_id, url, title, published_at, source_id) VALUES (?, ?, ?, ?, ?)').run('g-1', 'https://e.test/2', 'Laufey&#8217;s TGA Trailer &amp; more', '2026-12-04T00:00:00.000Z', 'pushsquare-news')
  assert.deepEqual(newsOf(db, 'g-1').map((n: { title: string }) => n.title), ['Gran Turismo 7\'s Free PS5 Update Adds Family Mode', 'Laufey’s TGA Trailer & more'])
})

// mf-06-news-wrong-lead-story
import { isTieInStory, oneStoryEach } from '../src/newsRank.ts'

test('mf-06: a trailer for a series of the same name does not lead the game (Hogwarts Legacy, HBO)', () => {
  const items = [
    { title: "Harry Potter and the Philosopher's Stone | Official Final Trailer | HBO Max", date: '2026-12-26T00:00:00Z' },
    { title: 'Hogwarts Legacy Update 1.9 adds Hogsmeade', date: '2026-12-20T00:00:00Z' },
    { title: 'Hogwarts Legacy Mod Spotlight', date: '2026-11-20T00:00:00Z' },
    { title: 'Back to Hogwarts Celebration', date: '2026-10-20T00:00:00Z' },
  ]
  assert.equal(isTieInStory(items[0]!.title, 'Hogwarts Legacy'), true)
  assert.equal(isTieInStory('Hogwarts Legacy gets an HBO Max tie-in item', 'Hogwarts Legacy'), false)
  assert.equal(rankNews(items, 3, 'Hogwarts Legacy')[0]!.title, 'Hogwarts Legacy Update 1.9 adds Hogsmeade')
  // Only filler when fewer than three real stories exist: still shown, last.
  assert.equal(rankNews(items.slice(0, 2), 3, 'Hogwarts Legacy').map((i) => i.title).at(-1), items[0]!.title)
})

test('mf-06: one announcement shows once, the official post kept over the press ones', () => {
  const items = [
    { title: 'Team Cherry delivers for the holidays: A new Silksong expansion is coming next year', date: '2026-12-23T01:00:00Z', verification: 'reported' },
    { title: 'Hollow Knight: Silksong - Steelslayer Announced, New Free DLC Coming 2027', date: '2026-12-23T02:00:00Z', verification: 'reported' },
    { title: 'Steelslayer, a free expansion for Silksong, arrives next year', date: '2026-12-23T03:00:00Z', verification: 'official' },
    { title: 'All crest locations in Hollow Knight: Silksong', date: '2026-12-21T00:00:00Z', verification: 'reported' },
  ]
  const out = oneStoryEach(items, 'Hollow Knight: Silksong')
  assert.equal(out.filter((i) => /steelslayer/i.test(i.title)).length, 1)
  assert.equal(out.find((i) => /steelslayer/i.test(i.title))!.verification, 'official')
  // bug-314: "A new Silksong expansion is coming next year" is that same announcement too, so the guide is the only other story.
  assert.equal(out.length, 2)
})

test('mf-06: two guides with the same template, or the same word far apart, are different stories', () => {
  const items = [
    { title: 'How to unlock Undersea fast travel in Hollow Knight: Silksong', date: '2026-12-14T00:00:00Z' },
    { title: 'How to defeat Plasmalax in Hollow Knight Silksong', date: '2026-12-14T00:00:00Z' },
    { title: 'Steelslayer teased again', date: '2026-10-01T00:00:00Z' },
    { title: 'Steelslayer is real', date: '2026-12-01T00:00:00Z' },
  ]
  assert.equal(oneStoryEach(items, 'Hollow Knight: Silksong').length, 4)
})
