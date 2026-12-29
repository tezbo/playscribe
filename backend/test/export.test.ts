import assert from 'node:assert/strict'
import { mkdtempSync, readFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { confirmPlatform } from '../src/confirm.ts'
import { openDb } from '../src/db.ts'
import { exportStatic, SHAPE_STAMP } from '../src/export.ts'
import { registry } from '../src/registry.ts'
import { runIngest, seedGames } from '../src/ingest/pipeline.ts'
import { fakeFetch, rss } from './helpers.ts'

test('static feed: index, per-game files, latest and review, stable across quiet runs', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://blog.playstation.com/feed/': rss([{ title: 'Black Myth: Wukong Update 1.2 detailed for PS5', link: 'https://blog.playstation.com/wukong', date: '2026-10-20T10:00:00Z', body: '<ul><li>Added new boss</li></ul>' }]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  await runIngest(deps)
  const out = mkdtempSync(join(tmpdir(), 'feed-'))
  const read = (p: string) => JSON.parse(readFileSync(join(out, 'v1', p), 'utf8'))

  exportStatic(db, out)
  const index = read('index.json')
  assert.equal(index.games.length, Object.keys(registry.games).length)
  assert.equal(index.games.find((g: any) => g.id === 'wukong').latestReleaseId, 'wukong@1.2')
  assert.equal(read('games/wukong.json').releases[0].platforms[0].verification, 'pending')
  assert.equal(read('review.json').items[0].releaseId, 'wukong@1.2')
  assert.equal(read('latest.json').releases.length, 1)
  // The shape floor: an index entry's updatedAt is never before SHAPE_STAMP (so a device re-reads the history once after a change of shape),
  // while the feed's own updatedAt stays the real newest data change.
  assert.ok(index.games.find((g: any) => g.id === 'wukong').updatedAt >= SHAPE_STAMP)
  const realNewest = read('games/wukong.json').releases[0].updatedAt
  assert.equal(index.updatedAt, realNewest)
  assert.equal(read('latest.json').updatedAt, realNewest)

  const before = readFileSync(join(out, 'v1', 'index.json'), 'utf8')
  await runIngest(deps, { force: true })
  exportStatic(db, out)
  assert.equal(readFileSync(join(out, 'v1', 'index.json'), 'utf8'), before)

  confirmPlatform(db, 'wukong@1.2', 'ps5', { sourceId: 'playstation-blog' })
  exportStatic(db, out)
  assert.equal(read('games/wukong.json').releases[0].platforms[0].verification, 'official')
  assert.equal(read('review.json').items.length, 0)
})

// copy-untracked-no-updates-yet (Terry's Astro Bot, beta 3): a registry game with no patch source is listed in the index (its page
// still needs its basics), but the app must not say "No updates yet. Checked…" for it. The index says so with `patchSource: false`;
// every game with a source leaves the key out.
test('static feed: a game with no patch source is marked patchSource false in the index', async () => {
  const db = openDb(':memory:')
  const deps = { db, fetchFn: fakeFetch({}), igdb: null }
  await seedGames(deps)
  const out = mkdtempSync(join(tmpdir(), 'feed-'))
  exportStatic(db, out)
  const index = JSON.parse(readFileSync(join(out, 'v1', 'index.json'), 'utf8'))
  // bug-101: a game whose PS5 patch sources are all manual (the Call of Duty pages refuse our reader) has nothing the feed reads either.
  const manualOnly = (g: (typeof registry.games)[string]) => g.sources.some((s) => s.platforms.includes('ps5')) && g.sources.filter((s) => s.platforms.includes('ps5')).every((s) => s.fetch === 'manual')
  const sourceless = Object.entries(registry.games).filter(([, g]) => g.sources.length === 0 || manualOnly(g)).map(([id]) => id)
  assert.ok(sourceless.includes('astro-bot'), 'astro-bot has no patch source in the registry')
  for (const id of ['cod-mw4', 'cod-bo7', 'cod-bo6', 'cod-mw3', 'cod-warzone']) assert.ok(sourceless.includes(id), `${id} has only manual PS5 sources`)
  const { hasNoReadablePatchSource } = await import('../src/export.ts')
  assert.equal(hasNoReadablePatchSource('cod-mw4', 1), false, 'a served release wins')
  assert.equal(hasNoReadablePatchSource('wukong', 0), false, 'a readable source is a source, even before its first patch')
  for (const g of index.games) {
    if (sourceless.includes(g.id)) assert.equal(g.patchSource, false, `${g.id} is marked`)
    else assert.equal('patchSource' in g, false, `${g.id} has a source and carries no key`)
  }
})

test('honest miss: while a game\'s source fails, its index entry and game file say when its sources were last all read; once reads work again the key goes', async () => {
  const db = openDb(':memory:')
  const bandai = 'https://www.bandainamcoent.com/games/dawnwalker'
  let failing = false
  const ok = fakeFetch({})
  const fetchFn = (async (input: string | URL | Request, init?: RequestInit) =>
    failing && String(input instanceof Request ? input.url : input).startsWith(bandai) ? new Response('', { status: 500 }) : ok(input, init)) as typeof fetch
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  const out = mkdtempSync(join(tmpdir(), 'feed-'))
  const read = (p: string) => JSON.parse(readFileSync(join(out, 'v1', p), 'utf8'))
  const entry = () => read('index.json').games.find((g: any) => g.id === 'dawnwalker')

  await runIngest(deps, { force: true, games: ['dawnwalker'] })
  exportStatic(db, out)
  assert.equal('lastSuccessfulCheck' in entry(), false, 'every source read: nothing to say')
  const readAt = (db.prepare("SELECT last_ok_at FROM source_state WHERE source_id = 'dawnwalker-bandai-news'").get() as { last_ok_at: string }).last_ok_at
  assert.ok(readAt)

  failing = true
  await runIngest(deps, { force: true, games: ['dawnwalker'] })
  exportStatic(db, out)
  assert.equal(entry().lastSuccessfulCheck, readAt, 'the failing source\'s last good read, not the newer Steam read or the failed attempt')
  assert.equal(read('games/dawnwalker.json').lastSuccessfulCheck, readAt)
  assert.ok((db.prepare("SELECT last_fetched_at FROM source_state WHERE source_id = 'dawnwalker-bandai-news'").get() as { last_fetched_at: string }).last_fetched_at > readAt, 'the attempt is kept apart')
  assert.equal('lastSuccessfulCheck' in read('index.json').games.find((g: any) => g.id === 'wukong'), false, 'other games are untouched')

  failing = false
  await runIngest(deps, { force: true, games: ['dawnwalker'] })
  exportStatic(db, out)
  assert.equal('lastSuccessfulCheck' in entry(), false)
})

test('bug-169: notesUnreadable is true only while a notesGap game\'s newest live PS5 update has no notes', async () => {
  const { notesUnreadable } = await import('../src/export.ts')
  const rel = (id: string, items: number, over: object = {}) => ({ id, gameId: 'fortnite', notes: items ? [{ title: 'Changes', items: Array.from({ length: items }, () => ({ text: 'Fixed a crash on the map', category: 'fixed', ps5ProOnly: false, pcOnly: false })) }] : [], platforms: [{ platform: 'ps5', status: 'live', verification: 'official' }], ...over }) as never
  assert.equal(notesUnreadable('fortnite', [rel('a', 0), rel('b', 0)]), true)
  assert.equal(notesUnreadable('fortnite', [rel('a', 3), rel('b', 0)]), false, 'notes arrived for the newest update: the key goes')
  assert.equal(notesUnreadable('fortnite', [rel('p', 0, { ps4: true }), rel('a', 0)]), true, 'a PS4 patch is not the newest PS5 update')
  assert.equal(notesUnreadable('fortnite', []), false, 'nothing known yet')
  assert.equal(notesUnreadable('dawnwalker', [rel('a', 0)]), false, 'a game with a readable notes source never claims it')
})

test('s-notes-barred-games-link-the-notes: notesLink shows only while the newest live PS5 update has no notes, and is always https', async () => {
  const { notesLinkOf } = await import('../src/export.ts')
  const { registry } = await import('../src/registry.ts')
  const rel = (items: number, over: object = {}) => ({ id: 'r', gameId: 'fortnite', notes: items ? [{ title: 'Changes', items: [{ text: 'Fixed a crash', category: 'fixed', ps5ProOnly: false, pcOnly: false }] }] : [], platforms: [{ platform: 'ps5', status: 'live', verification: 'official' }], ...over }) as never
  assert.equal(notesLinkOf('fortnite', [rel(0)]), 'https://www.fortnite.com/news')
  assert.equal(notesLinkOf('fortnite', []), 'https://www.fortnite.com/news', 'no live PS5 update yet still links')
  assert.equal(notesLinkOf('fortnite', [rel(2)]), undefined, 'notes arrived: no link beside them')
  assert.equal(notesLinkOf('dawnwalker', [rel(0)]), undefined, 'a game with no notesLink')
  assert.equal(notesLinkOf('fall-guys-119313', [rel(0)]), 'https://fallguys.com/news', 'a game with no registry entry links from notes-links.json')
  for (const [id, u] of Object.entries(JSON.parse(readFileSync(new URL('../src/sources/notes-links.json', import.meta.url), 'utf8')) as Record<string, string>)) if (!id.startsWith('_')) assert.match(u, /^https:\/\/[^/ ]+\//, `${id} link is a plain https address`)
  for (const [id, g] of Object.entries(registry.games)) if (g.notesLink) assert.match(g.notesLink, /^https:\/\/[^/ ]+\//, `${id} notesLink is a plain https address`)
})

test('bug-170: registered popular games with no source get a feed file with their official link; an unpopular auto game with no release stays out', async () => {
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  const out = mkdtempSync(join(tmpdir(), 'ps-'))
  exportStatic(db, out)
  const index = JSON.parse(readFileSync(join(out, 'v1', 'index.json'), 'utf8')).games as { id: string; igdbId: number; patchSource?: boolean }[]
  for (const id of ['gta-vi', 'the-last-of-us-part-ii', 'horizon-zero-dawn', 'honkai-star-rail', 'unicorn-overlord', 'silver-palace', 'end-of-abyss', 'efootball-2024']) {
    const g = index.find((x) => x.id === id)
    assert.ok(g, `${id} is in the index`)
    assert.equal(g!.patchSource, false, `${id} says the feed has no patch source`)
    assert.ok(readFileSync(join(out, 'v1', 'games', `${id}.json`), 'utf8').length > 10, `${id} has a file`)
  }
})

test('bug-212: a PS Plus lineup game with no release yet gets a feed file; the same game off the lineup stays out', async () => {
  const db = openDb(':memory:')
  const { upsertAutoGame } = await import('../src/store.ts')
  upsertAutoGame(db, { id: 'lineup-game-999001', name: 'Lineup Game', igdbId: 999001, steamAppId: 111, ps5Release: null })
  upsertAutoGame(db, { id: 'other-game-999002', name: 'Other Game', igdbId: 999002, steamAppId: 222, ps5Release: null })
  db.prepare('INSERT INTO plus_covers (name, cover_id, igdb_id, checked_at) VALUES (?, ?, ?, ?)').run('Lineup Game', 'co1abc', 999001, new Date().toISOString())
  const out = mkdtempSync(join(tmpdir(), 'ps-'))
  exportStatic(db, out)
  const index = JSON.parse(readFileSync(join(out, 'v1', 'index.json'), 'utf8')).games as { id: string }[]
  assert.ok(index.some((g) => g.id === 'lineup-game-999001' && (g as { plusLineup?: boolean }).plusLineup === true), 'the lineup game is in the index, marked plusLineup')
  assert.ok(!index.some((g) => g.id === 'other-game-999002'), 'an unpopular auto game with no release stays out')
  // The whole guard path the Feed runs on this export (the 19 Dec red run failed here): the lineup game passes it.
  const { feedProblems } = await import('../src/quality.ts')
  assert.deepEqual(feedProblems(out, { plusGames: false }), [])
})

test('news-archive: a news file carries newestAt, the date of the newest story it lists, and none when it lists none', async () => {
  const db = openDb(':memory:')
  const { upsertAutoGame, addNews } = await import('../src/store.ts')
  upsertAutoGame(db, { id: 'lineup-game-999001', name: 'Lineup Game', igdbId: 999001, steamAppId: 111, ps5Release: null })
  upsertAutoGame(db, { id: 'quiet-game-999003', name: 'Quiet Game', igdbId: 999003, steamAppId: 333, ps5Release: null })
  const t = new Date().toISOString()
  db.prepare('INSERT INTO plus_covers (name, cover_id, igdb_id, checked_at) VALUES (?, ?, ?, ?)').run('Lineup Game', 'co1abc', 999001, t)
  db.prepare('INSERT INTO plus_covers (name, cover_id, igdb_id, checked_at) VALUES (?, ?, ?, ?)').run('Quiet Game', 'co1abd', 999003, t)
  for (const [i, at] of ['2026-11-01T00:00:00.000Z', '2026-12-10T00:00:00.000Z', '2026-12-01T00:00:00.000Z', '2026-12-12T00:00:00.000Z'].entries())
    addNews(db, 'lineup-game-999001', { url: `https://e.test/${i}`, title: i === 3 ? 'Lineup Game deal 20% off at Amazon' : `Lineup Game story ${i}`, publishedAt: at, sourceId: 'pushsquare-news' })
  const out = mkdtempSync(join(tmpdir(), 'ps-'))
  exportStatic(db, out)
  const read = (id: string) => JSON.parse(readFileSync(join(out, 'v1', 'news', `${id}.json`), 'utf8'))
  assert.equal(read('lineup-game-999001').newestAt, '2026-12-10T00:00:00.000Z', 'newest listed story; the deal is dropped once 3 real stories exist')
  assert.deepEqual(read('quiet-game-999003'), { items: [] }, 'no stories: no newestAt')
})

// data-persona-games-sweep-08: an auto game with no Steam page reads nothing, so its page must say "can't get", never "No PS5 updates found yet".
test('static feed: an auto-onboarded game with no Steam page and no release is marked patchSource false; one with a Steam page is not', async () => {
  const db = openDb(':memory:')
  const { upsertAutoGame } = await import('../src/store.ts')
  upsertAutoGame(db, { id: 'no-steam-999011', name: 'No Steam', igdbId: 999011, steamAppId: null, ps5Release: null })
  upsertAutoGame(db, { id: 'with-steam-999012', name: 'With Steam', igdbId: 999012, steamAppId: 222, ps5Release: null })
  const t = new Date().toISOString()
  for (const [n, c, i] of [['No Steam', 'co1x1', 999011], ['With Steam', 'co1x2', 999012]] as const) db.prepare('INSERT INTO plus_covers (name, cover_id, igdb_id, checked_at) VALUES (?, ?, ?, ?)').run(n, c, i, t)
  const out = mkdtempSync(join(tmpdir(), 'ps-'))
  exportStatic(db, out)
  const index = JSON.parse(readFileSync(join(out, 'v1', 'index.json'), 'utf8')).games as { id: string; patchSource?: boolean }[]
  assert.equal(index.find((g) => g.id === 'no-steam-999011')?.patchSource, false)
  assert.equal('patchSource' in index.find((g) => g.id === 'with-steam-999012')!, false)
})

// bug-221: Sony first-party PC ports serve PC rows only; the index says their PS5 updates cannot be read, until a PS5 row exists.
test('isPs5Unreadable: a listed game with PC rows only is flagged; a live PS5 row clears it; an unlisted game is never flagged', async () => {
  const { isPs5Unreadable } = await import('../src/export.ts')
  const row = (platform: 'pc' | 'ps5', status: string) => ({ platforms: [{ platform, status }] }) as never
  assert.equal(isPs5Unreadable('god-of-war-19560', [row('pc', 'live')]), true)
  assert.equal(isPs5Unreadable('god-of-war-19560', []), true)
  assert.equal(isPs5Unreadable('god-of-war-19560', [row('pc', 'live'), row('ps5', 'live')]), false)
  assert.equal(isPs5Unreadable('inscryption-139090', [row('pc', 'live')]), false)
})

test('mf-01: games/<id>.json carries contentLaunches only from an official "out now" headline, absent otherwise', async () => {
  const { addNews } = await import('../src/store.ts')
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  const id = 'wukong'
  const out = mkdtempSync(join(tmpdir(), 'feed-'))
  exportStatic(db, out)
  assert.equal('contentLaunches' in JSON.parse(readFileSync(join(out, 'v1', 'games', `${id}.json`), 'utf8')), false)
  const today = new Date().toISOString().slice(0, 10)
  addNews(db, id, { url: 'https://e.test/launch', title: 'The Frozen Expansion Out Now', publishedAt: `${today}T01:00:00Z`, sourceId: 'pushsquare-news' })
  exportStatic(db, out)
  assert.equal('contentLaunches' in JSON.parse(readFileSync(join(out, 'v1', 'games', `${id}.json`), 'utf8')), false, 'a press headline is not a launch')
  addNews(db, id, { url: 'https://e.test/launch2', title: 'The Frozen Expansion Out Now', publishedAt: `${today}T01:00:00Z`, sourceId: 'studio-test' })
  exportStatic(db, out)
  const l = JSON.parse(readFileSync(join(out, 'v1', 'games', `${id}.json`), 'utf8')).contentLaunches
  assert.deepEqual(l, [{ id: `${id}@${today}`, name: 'The Frozen Expansion', kind: 'expansion', date: today }])
})
