import assert from 'node:assert/strict'
import { test } from 'node:test'
import { openDb } from '../src/db.ts'
import { readFileSync } from 'node:fs'
import { extractNotes } from '../src/ingest/notes.ts'
import { fetchPosts, looksLikePatch, bodyAnnouncesPatch, kineticIndex, kineticArticle, ubisoftArticleMarkdown, ubisoftNewsItems, bandaiUpdateLinks, codPatchLinks, parseBandaiArticle, parseCodPatchNotes, parseStatuspage, blueskyTitle, isStreamPromo, parseMojangNotes, parseRiotNews, riotArticleHtml, nmsReleaseLog, nmsArticle, poeForumLinks, parsePoeThread, zonedTime ,pubgPosts,pubgArticleHtml } from '../src/ingest/adapters.ts'
import { pcNumberIsTitled, runIngest, seedGames } from '../src/ingest/pipeline.ts'
import { ps5SizeOf } from '../src/ingest/classify.ts'
import { isTestBuildPost } from '../src/ingest/claims.ts'
import { registry } from '../src/registry.ts'
import * as store from '../src/store.ts'
import { queueNewPs5 } from '../src/push/notify.ts'
import { steamAppIdFromWebsites } from '../src/ingest/igdb.ts'
import type { FetchFn } from '../src/http.ts'
import type { SourceDef } from '../src/registry.ts'
import { fakeFetch, rss, steamNews } from './helpers.ts'

// feed-sony-first-party-patch-source: official PS5 sources for games that had none. Each fixture is trimmed from the live source.
const ps5Of = (db: ReturnType<typeof openDb>, id: string) => store.getRelease(db, id)?.platforms.find((p) => p.platform === 'ps5')
const ingest = async (routes: Record<string, string>) => {
  const db = openDb(':memory:')
  const deps = { db, fetchFn: fakeFetch(routes), igdb: null }
  await seedGames(deps)
  const summary = await runIngest(deps, { force: true })
  return { db, summary }
}
const releasesOf = (db: ReturnType<typeof openDb>, game: string) => (db.prepare('SELECT id FROM releases WHERE game_id = ? ORDER BY id').all(game) as { id: string }[]).map((r) => r.id)
const bsky = (posts: { text: string; at: string; repost?: boolean; handle?: string }[], handle: string) =>
  JSON.stringify({
    feed: posts.map((p, i) => ({
      post: { uri: `at://did:plc:x/app.bsky.feed.post/${handle.slice(0, 3)}${i}`, author: { handle: p.handle ?? handle }, record: { text: p.text, createdAt: p.at } },
      ...(p.repost ? { reason: { $type: 'app.bsky.feed.defs#reasonRepost' } } : {}),
    })),
  })

test('Alan Wake 2: Remedy\'s feed gives the update, its own PS5 build, and its date; the PC number is not the name; other posts are not releases', async () => {
  const { db } = await ingest({
    'https://www.alanwake.com/feed/': rss([
      {
        title: 'Alan Wake 2 update 1.2.11 notes',
        link: 'https://www.alanwake.com/news/alan-wake-2-update-1-2-11-notes/',
        date: '2026-10-21T12:00:32Z',
        body: 'These are the latest update notes for Alan Wake 2 21st October 2026 PlayStation 5 (1.200.011) Xbox Series (1.2.0.11) PC (1.2.11) Improvements and additions [PC] Updated FSR support to FSR 4.1 Fixes Fixed HDR toggle to show as intended with compatible displays.',
      },
      { title: 'Alan Wake Remastered PC update notes (1.33)', link: 'https://www.alanwake.com/news/remastered/', date: '2026-02-26T10:45:39Z', body: 'PC only' },
      { title: 'The Anniversary Update explained', link: 'https://www.alanwake.com/news/anniversary/', date: '2024-10-21T13:00:30Z', body: 'Alan Wake 2 gets an update.' },
      { title: 'Gameplay Assist: Making Alan Wake 2 More Approachable', link: 'https://www.alanwake.com/news/assist/', date: '2025-02-06T13:55:45Z', body: 'Alan Wake 2 is easier to pick up.' },
    ]),
  })
  assert.deepEqual(releasesOf(db, 'alan-wake-2'), ['alan-wake-2@1.2.11'])
  const r = store.getRelease(db, 'alan-wake-2@1.2.11')!
  assert.equal(r.displayName, 'Update', 'the PC number 1.2.11 is not shown as the update name')
  const ps5 = ps5Of(db, 'alan-wake-2@1.2.11')!
  assert.deepEqual([ps5.status, ps5.verification, ps5.version?.value, ps5.liveAt?.value.slice(0, 10)], ['live', 'official', '01.200.011', '2026-10-21'])
  assert.ok(!releasesOf(db, 'alan-wake-2').some((id) => /1\.33|assist|2024/i.test(id)), 'feature posts (The Anniversary Update explained) are not releases')
})

test('Ghost of Yotei and Wolverine: the studios\' own Bluesky posts make PS5 releases; reposts, promo and other games\' posts do not', async () => {
  const { db } = await ingest({
    'https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=suckerpunchprod.bsky.social': bsky(
      [
        { text: 'Patch 2.09 for Ghost of Yōtei is now live. This patch adds the option to not skip the prologue when starting New Game+, and fixes an issue that caused a crash.', at: '2026-10-30T17:00:00.000Z' },
        { text: 'Ghost of Yōtei Complete Edition is coming on October 1! Learn about our new story expansion.', at: '2026-08-12T16:00:00.000Z' },
        { text: 'Patch 9.9 for Ghost of Tsushima is now live.', at: '2026-10-31T17:00:00.000Z', repost: true },
      ],
      'suckerpunchprod.bsky.social',
    ),
    'https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=insomniac.games': bsky(
      [
        { text: 'Marvel’s Spider-Man 2 now uses QSSR via our latest update, delivering improvements to image sharpness.', at: '2026-11-13T17:00:00.000Z' },
        { text: '🚨 Our latest update for Marvel’s #WolverinePS5 is live and adds a new ‘Hint’ toggle for story-related Scent trails based on community feedback!', at: '2026-10-06T17:00:00.000Z' },
      ],
      'insomniac.games',
    ),
  })
  assert.deepEqual(releasesOf(db, 'yotei'), ['yotei@2.09'])
  const y = ps5Of(db, 'yotei@2.09')!
  assert.deepEqual([y.status, y.verification, y.liveAt?.value.slice(0, 10)], ['live', 'official', '2026-10-30'])
  assert.equal(store.getRelease(db, 'yotei@2.09')!.displayName, 'Patch 2.09')
  const w = releasesOf(db, 'wolverine')
  assert.equal(w.length, 1, 'only the Wolverine post, not the Spider-Man 2 one')
  const wp = ps5Of(db, w[0]!)!
  assert.deepEqual([wp.status, wp.verification, wp.liveAt?.value.slice(0, 10)], ['live', 'official', '2026-10-06'])
})

test('Fortnite: Epic\'s status page makes a release when the downtime is Completed, dated then; scheduled downtime and other incidents are not releases', async () => {
  const item = (title: string, desc: string, pub: string, id: string) => `<item><title>${title}</title><description>${desc}</description><pubDate>${pub}</pubDate><link>https://status.epicgames.com/incidents/${id}</link><guid>https://status.epicgames.com/incidents/${id}</guid></item>`
  const done = (t: string, d: string) => `&lt;p&gt; &lt;small&gt;Nov &lt;var data-var='date'&gt;${d}&lt;/var&gt;, &lt;var data-var='time'&gt;${t}&lt;/var&gt; UTC&lt;/small&gt;&lt;br&gt; &lt;strong&gt;Completed&lt;/strong&gt; - The scheduled maintenance has been completed. &lt;/p&gt;`
  const feed = `<?xml version="1.0"?><rss><channel>${[
    item('Fortnite: Downtime for v43.10 Update', `&lt;p&gt; &lt;small&gt;Nov &lt;var data-var=&apos;date&apos;&gt;12&lt;/var&gt;, &lt;var data-var=&apos;time&apos;&gt;10:49&lt;/var&gt; UTC&lt;/small&gt;&lt;br&gt; &lt;strong&gt;Completed&lt;/strong&gt; - The scheduled maintenance has been completed. &lt;/p&gt; &lt;p&gt; &lt;small&gt;Nov &lt;var data-var=&apos;date&apos;&gt;12&lt;/var&gt;, &lt;var data-var=&apos;time&apos;&gt;09:00&lt;/var&gt; UTC&lt;/small&gt;&lt;br&gt; &lt;strong&gt;In progress&lt;/strong&gt; - Scheduled maintenance is currently in progress. We will provide updates as necessary. &lt;/p&gt; &lt;p&gt; &lt;small&gt;Nov &lt;var data-var=&apos;date&apos;&gt;11&lt;/var&gt;, &lt;var data-var=&apos;time&apos;&gt;22:49&lt;/var&gt; UTC&lt;/small&gt;&lt;br&gt; &lt;strong&gt;Scheduled&lt;/strong&gt; - ⏰ Scheduled downtime for v43.10 begins at 4 AM ET (9 AM UTC). &lt;br /&gt;&lt;br /&gt;Matchmaking will be disabled 30 minutes prior. &lt;/p&gt;`, 'Thu, 12 Nov 2026 10:49:20 +0000', 'a1'),
    item('Fortnite: Downtime for v43.20 Update', '&lt;p&gt;&lt;strong&gt;Scheduled&lt;/strong&gt; - Scheduled downtime for v43.20 begins at 9 AM UTC.&lt;/p&gt;', 'Tue, 24 Nov 2026 22:49:20 +0000', 'a2'),
    item('EOS Maintenance', done('08:00', '10'), 'Tue, 10 Nov 2026 07:30:12 +0000', 'a3'),
    item('Fortnite Login and Matchmaking Issues', '&lt;p&gt;&lt;strong&gt;Resolved&lt;/strong&gt; - restored.&lt;/p&gt;', 'Wed, 18 Nov 2026 19:19:10 +0000', 'a4'),
  ].join('')}</channel></rss>`
  assert.deepEqual(parseStatuspage('x', feed).map((p) => p.title), ['Update v43.10', 'EOS Maintenance'], 'only completed items')
  const { db } = await ingest({ 'https://status.epicgames.com/history.rss': feed })
  assert.deepEqual(releasesOf(db, 'fortnite'), ['fortnite@43.10'])
  const f = ps5Of(db, 'fortnite@43.10')!
  assert.deepEqual([f.status, f.verification, f.liveAt?.value.slice(0, 10)], ['live', 'official', '2026-11-12'])
  assert.equal(f.liveAt?.value, '2026-11-12T10:49:20.000Z', 'dated at the Completed time (the real v43.10 item), not the 09:00 start or the 22:49 scheduling')
  // bug-100: the maintenance sentence says the update went live, not what changed, so the update has no notes and no headline built from it.
  const rel = store.getRelease(db, 'fortnite@43.10')!
  assert.deepEqual(rel.notes, [])
  assert.equal(rel.headline, undefined)
  assert.equal(rel.keyChanges, undefined)
  // A release stored with that sentence before this rule is served without it.
  db.prepare("UPDATE releases SET notes = ? WHERE id = 'fortnite@43.10'").run(JSON.stringify([{ title: 'Changes', items: [{ text: 'Fortnite: Downtime for v43.10 Update. Completed - The scheduled maintenance has been completed.', ps5ProOnly: false, pcOnly: false, category: 'other' }] }]))
  assert.deepEqual(store.getRelease(db, 'fortnite@43.10')!.notes, [])
})

test('the PC number in a studio title is dropped only when the post lists it as PC; no other official RSS name changes', async () => {
  assert.ok(pcNumberIsTitled('Update 1.2.11', 'PlayStation 5 (1.200.011) Xbox Series (1.2.0.11) PC (1.2.11)'))
  assert.ok(!pcNumberIsTitled('Update 1.200.011', 'PlayStation 5 (1.200.011) PC (1.2.11)'), 'a title carrying the PS5 build keeps it')
  assert.ok(!pcNumberIsTitled('Patch 2.09', 'PS5 (1.200.011) is live. PC (1.2.11)'))
  assert.ok(!pcNumberIsTitled('Update', 'PS5 (1.200.011) PC (1.2.11)'), 'no number in the name, nothing to drop')
})

test('a PS5-only official post promising a patch ("will be live soon") does not make the PS5 row official', async () => {
  const { db } = await ingest({
    'https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=suckerpunchprod.bsky.social': bsky([{ text: 'Patch 2.10 for Ghost of Yōtei will be live soon. Details to follow.', at: '2026-11-01T17:00:00.000Z' }], 'suckerpunchprod.bsky.social'),
  })
  const ids = releasesOf(db, 'yotei')
  assert.ok(ids.length > 0, 'the post is a release, so the check below ran')
  for (const id of ids) assert.notEqual(ps5Of(db, id)!.verification, 'official', id)
})

test('a livestream promo that says "update" is not a patch post; a version number keeps it one', () => {
  assert.equal(isStreamPromo("Let's play the latest update for Marvel's Wolverine! Join us on Twitch to see how far Insomniacs can go in the Endless Gauntlet, live now: insom.games/live"), true)
  assert.equal(isStreamPromo('Patch 1.4.2 is out now for Marvel\u2019s Wolverine. We are streaming it on Twitch at 6pm.'), false)
  assert.equal(isStreamPromo('The latest update is live now!'), false)
  assert.equal(isStreamPromo('Update 7 is live now'), false)
  assert.equal(isStreamPromo('Fixes texture streaming hitches on PS5 in the latest update.'), false)
  assert.equal(isStreamPromo('We just deployed a new update for Marvel\u2019s Wolverine. It fixes things.'), false)
})

test('blueskyTitle names the patch the studio names, else the first sentence', () => {
  assert.equal(blueskyTitle('Patch 2.09 for Ghost of Yōtei is now live. More below.'), 'Patch 2.09')
  assert.equal(blueskyTitle('Hotfix 1.4.2 is out now on PS5'), 'Hotfix 1.4.2')
  assert.equal(blueskyTitle('We just deployed a new update for Marvel\u2019s Wolverine. It fixes things.'), 'Update')
  assert.equal(blueskyTitle('Today, we deployed a hotfix for Marvel\u2019s Wolverine that includes new toggles.'), 'Hotfix')
  assert.equal(blueskyTitle('Ghost of Y\u014dtei Complete Edition is coming on October 1!'), 'Ghost of Y\u014dtei Complete Edition is coming on October 1!')
})

// Terry, 22 Nov: "Not having a source for patches is NOT acceptable. Ever." Every registry game has a source, or a written, dated gap
// with a next step. A game with neither fails here, so a new game cannot be added without one.
test('every registry game has a patch source or a written source gap', () => {
  const bare = Object.entries(registry.games).filter(([, g]) => g.sources.length === 0 && !g.sourceGap).map(([id]) => id)
  assert.deepEqual(bare, [], `registry games with no source and no sourceGap: ${bare.join(', ')}`)
  for (const [id, g] of Object.entries(registry.games)) {
    if (g.sources.length && g.sourceGap) assert.fail(`${id} has sources, so its sourceGap is stale`)
    if (g.sourceGap) for (const k of ['reason', 'next', 'since'] as const) assert.ok(g.sourceGap[k]?.length > 3, `${id}.sourceGap.${k}`)
  }
})

test('the games Terry flagged on 22 Nov: four have an official source, the rest are written gaps; no unofficial account is a source', () => {
  for (const id of ['alan-wake-2', 'yotei', 'wolverine', 'fortnite']) assert.ok(registry.games[id]!.sources.some((s) => s.trust === 'official' && s.fetch === 'auto'), id)
  for (const id of ['gt7', 'astro-bot', 'genshin-impact']) assert.ok(registry.games[id]!.sourceGap, id)
  for (const g of Object.values(registry.games))
    for (const s of g.sources) assert.ok(!/fortnite-(game|status)\.bsky\.social/.test(s.url), `${s.id}: those accounts say they are unaffiliated with Epic`)
})

test('Minecraft: Mojang\'s Bedrock patch-notes file makes one dated update per entry, named by its version', () => {
  const posts = parseMojangNotes('m', [
    { title: 'Minecraft: Bedrock Edition 26.60 Changelog', version: '26.60', date: '2026-10-27', shortText: 'Brrrr!' },
    { title: '26.40 Chaos', version: '26.40', date: '2026-08-04T15:46:00.367Z' },
    { title: 'Broken', date: 'soon' },
  ], { '26.60': '<p>Added drops</p><p>Fixed a crash</p>' })
  assert.deepEqual(posts.map((p) => [p.title, p.publishedAt]), [['Update 26.60', '2026-10-27T00:00:00.000Z'], ['Update 26.40', '2026-08-04T15:46:00.367Z']])
  // The body keeps its markup, so the notes parser can make sections and items of it (bug-074: one 60,000-character item was shown as nothing).
  const sections = extractNotes(posts[0]!.body)
  assert.deepEqual(sections.map((s) => [s.title, s.items.map((i) => i.text)]), [['Changes', ['Added drops', 'Fixed a crash']]])
  const big = parseMojangNotes('m', [{ title: 'x', version: '26.50', date: '2026-09-15' }], { '26.50': '<p>Wilderness Bound is out now!<h1>Game Drop 3</h1><h2>Camp</h2><ul><li>New structure in:<ul><li>Meadow<li>Forest</ul><li>Chests hold loot</ul><h2>Blocks</h2><ul><li>Wool Stairs added</ul>' })
  assert.deepEqual(extractNotes(big[0]!.body).map((s) => [s.title, s.items.length]), [['Camp', 4], ['Blocks', 1]])  // the intro line ("Wilderness Bound is out now!") before the first heading is not a change (bug-099)
})

test('Minecraft: the Bedrock notes are about every Bedrock platform, so a post that says "PlayStation" and not "PS5" still counts (bug-074)', () => {
  const src = registry.games.minecraft!.sources.find((s) => s.id === 'minecraft-bedrock-notes')!
  assert.equal(src.ps5Signal, 'always')
})

test('Valorant: the game-updates page lists patch notes with Riot\'s own publish time; other categories are skipped', () => {
  const item = (title: string, cat: string, url: string) => ({ title, action: { type: 'weblink', payload: { url } }, category: { machineName: cat }, description: { type: 'html', body: 'Replays bookmarks' }, publishedAt: '2026-11-10T14:00:00.000Z', analytics: { contentId: url } })
  const html = `<html><script id="__NEXT_DATA__" type="application/json">${JSON.stringify({ props: { pageProps: { page: { blades: [{ items: [item('VALORANT Patch Notes 13.10', 'game_updates', '/en-us/news/game-updates/valorant-patch-notes-13-10'), item('Esports news', 'esports', '/en-us/news/esports/x')] }] } } } })}</script></html>`
  const posts = parseRiotNews('v', 'https://playvalorant.com', html)
  assert.deepEqual(posts.map((p) => [p.title, p.url, p.publishedAt]), [['VALORANT Patch Notes 13.10', 'https://playvalorant.com/en-us/news/game-updates/valorant-patch-notes-13-10', '2026-11-10T14:00:00.000Z']])
  assert.deepEqual(parseRiotNews('v', 'https://playvalorant.com', '<html></html>'), [])
})

// PUBG: its Steam posts made a PS5 release per patch with no notes; pubg.com's own patch-notes pages (labelled PC and CONSOLE) have them.
// The fixture is the live list state and the first part of the 44.2 page (1 Dec 2026), with the inline styles dropped.
test('PUBG: pubg.com patch-notes posts join the Steam release of the same version and give it its notes, pending a person', async () => {
  const f = JSON.parse(readFileSync(new URL('./fixtures/pubg-patch-notes.json', import.meta.url), 'utf8')) as { listing: string; article: string }
  assert.deepEqual(pubgPosts('p', f.listing).map((p) => [p.postId, p.title, p.publishedAt]), [
    ['11419', 'Patch Notes - Update 44.2', '2026-12-01T06:00:00.000Z'],
    ['11338', 'Patch Notes - Update 44.1', '2026-11-03T06:00:00.000Z'],
    ['11136', 'Patch Notes - Update 43.2', '2026-10-13T06:00:00.000Z'],
  ])
  assert.match(pubgArticleHtml(f.article), /Live Maintenance Schedule/)
  assert.doesNotMatch(pubgArticleHtml(f.article), /style=/)
  const at = (n: number) => new Date(Date.now() - n * 3600e3).toISOString()
  const { db } = await ingest({
    'https://pubg.com/en/news/11419': f.article,
    'https://pubg.com/en/news/11338': f.article,
    'https://pubg.com/en/news/11136': f.article,
    'https://pubg.com/en/news?category=patch_notes': f.listing.replace(/2026-12-01 06:00:00/, at(30).slice(0, 19).replace('T', ' ')),
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=578080&': steamNews([{ gid: 'p1', title: 'Update 44.2', date: at(31), contents: 'Update 44.2 is live.', tags: ['patchnotes'] }]),
  })
  const ids = releasesOf(db, 'pubg-battlegrounds-27789')
  assert.ok(ids.includes('pubg-battlegrounds-27789@44.2'), ids.join())
  assert.equal(ids.filter((i) => i.includes('44.2')).length, 1, 'one release for 44.2, not one per source')
  const r = store.getRelease(db, 'pubg-battlegrounds-27789@44.2')!
  assert.ok(r.notes.reduce((n, g) => n + g.items.length, 0) > 3, 'the notes come from the pubg.com page')
  assert.notEqual(ps5Of(db, r.id)?.verification, 'official', 'the page says CONSOLE, never PS5: a person confirms')
})

// core-valorant-riot-notes (gap-queue rank 21): Valorant showed "No updates yet" although Riot posts real notes every week. Two causes: the
// post's own text never names PS5 (the notes are shared across platforms), and the listing carries only a one-line blurb.
// The fixture is the rich text of the live 13.11 page (1 Dec 2026), trimmed to its text blades.
test('Valorant: each patch page is read for its notes, the update is a PS5 update from the console launch on, and older posts make nothing', async () => {
  const art = JSON.parse(readFileSync(new URL('./fixtures/valorant-patch-13-11.json', import.meta.url), 'utf8')) as { richText: string[] }
  const page = (blades: object[]) => `<html><script id="__NEXT_DATA__" type="application/json">${JSON.stringify({ props: { pageProps: { page: { blades } } } })}</script></html>`
  const item = (title: string, cat: string, url: string, at: string) => ({ title, action: { type: 'weblink', payload: { url } }, category: { machineName: cat }, description: { type: 'html', body: 'Warden buffs' }, publishedAt: at, analytics: { contentId: url } })
  const listing = page([{ items: [
    item('VALORANT Patch Notes 13.11', 'game_updates', '/en-us/news/game-updates/valorant-patch-notes-13-11/', '2026-12-01T14:00:00.000Z'),
    item('VALORANT Patch Notes 7.09', 'game_updates', '/en-us/news/game-updates/valorant-patch-notes-7-09/', '2023-05-16T14:00:00.000Z'),
    item('Esports news', 'esports', '/en-us/news/esports/x', '2026-12-02T14:00:00.000Z'),
  ] }])
  assert.match(riotArticleHtml(page(art.richText.map((body) => ({ richText: { type: 'html', body } })))), /BUG FIXES/)
  const { db } = await ingest({
    'https://playvalorant.com/en-us/news/game-updates/valorant-patch-notes-13-11': page(art.richText.map((body) => ({ richText: { type: 'html', body } }))),
    'https://playvalorant.com/en-us/news/game-updates/': listing,
  })
  assert.deepEqual(releasesOf(db, 'valorant'), ['valorant@13.11'], 'the 2023 patch is before the console launch and the esports post is not a patch')
  const r = store.getRelease(db, 'valorant@13.11')!
  assert.ok(r.notes.some((n) => /bug fixes/i.test(n.title) && n.items.length > 5), 'the notes come from the article, not the blurb')
  assert.equal(ps5Of(db, 'valorant@13.11')?.verification, 'pending', 'Riot never names PS5 in its notes, so the row waits for a person')
})

// Quinn, #821: pending must hold in code, not by luck of the wording. A patch that says "now available" and has no future word would
// otherwise make the PS5 row official and live (the liveHere rule for official always-PS5 sources) with no person checking.
test('Valorant: a patch whose text says "now available" still waits for a person (alwaysPending), and a stated time does not make it official', async () => {
  const body = '<h2>AGENTS</h2><ul><li>The new Agent is now available. Fixed an issue where abilities cast twice.</li></ul>'
  const page = (blades: object[]) => `<html><script id="__NEXT_DATA__" type="application/json">${JSON.stringify({ props: { pageProps: { page: { blades } } } })}</script></html>`
  const at = new Date(Date.now() - 36 * 3600e3).toISOString()
  const listing = page([{ items: [{ title: 'VALORANT Patch Notes 99.01', action: { type: 'weblink', payload: { url: '/en-us/news/game-updates/valorant-patch-notes-99-01/' } }, category: { machineName: 'game_updates' }, description: { type: 'html', body: 'x' }, publishedAt: at, analytics: { contentId: 'v9901' } }] }])
  const { db } = await ingest({
    'https://playvalorant.com/en-us/news/game-updates/valorant-patch-notes-99-01': page([{ richText: { type: 'html', body } }]),
    'https://playvalorant.com/en-us/news/game-updates/': listing,
  })
  const row = ps5Of(db, 'valorant@99.01')
  assert.ok(row, 'the patch is a PS5 update row')
  assert.equal(row!.verification, 'pending')
  assert.equal(registry.games.valorant!.sources[0]!.alwaysPending, true)
})

// gap-queue (No Man's Sky, 6 Dec): the studio's release log is readable and lists, per patch, the platforms it is out on. The fixtures are
// the live listing and the 7.16 page (2 Dec 2026), trimmed. A patch badged PS5 makes an official PS5 row; one badged PC only makes none.
test("No Man's Sky: the release log's PS5 badge makes the PS5 row official, and a PC-only patch makes no PS5 row", async () => {
  const fx = (n: string) => readFileSync(new URL(`./fixtures/${n}`, import.meta.url), 'utf8')
  const items = nmsReleaseLog(fx('nms-release-log.html'))
  assert.deepEqual(items.map((i) => [i.path, i.platforms.includes('PS5')]), [['/2026/12/holiday-expeditions-2026-7-16/', true], ['/2026/11/holiday-expeditions-2026-7-15-1/', false]])
  const art = nmsArticle(fx('nms-patch-7-16.html'))
  assert.equal(art.date, '2026-12-02T00:00:00.000Z')
  const pc = '<main><div class="post-meta"><span class="date">November 20, 2026</span></div><div class="block"><p>Hello</p><p><strong>Bug Fixes</strong></p><ul><li>Fixed a hang.</li></ul></div></main>'
  const { db } = await ingest({
    'https://www.nomanssky.com/release-log/': fx('nms-release-log.html'),
    'https://www.nomanssky.com/2026/12/holiday-expeditions-2026-7-16/': fx('nms-patch-7-16.html'),
    'https://www.nomanssky.com/2026/11/holiday-expeditions-2026-7-15-1/': pc,
  })
  const ids = releasesOf(db, 'no-mans-sky')
  assert.ok(ids.some((i) => i.endsWith('7.16')), `7.16 is a release (${ids})`)
  const r = store.getRelease(db, ids.find((i) => i.endsWith('7.16'))!)!
  assert.ok(r.notes.some((n) => /bug fixes/i.test(n.title) && n.items.length > 5), 'notes come from the patch page')
  assert.equal(ps5Of(db, r.id)?.verification, 'official')
  const old = ids.find((i) => i.endsWith('7.15.1'))
  if (old) assert.equal(ps5Of(db, old), undefined, 'a PC-only patch has no PS5 row')
})

// gap-queue (The Witcher 3 Remastered, no feed file): CD Projekt's Steam posts for the 2026 Remastered carry patch notes; the game now has its own entry
// that reads only those patch posts, so its updates are no longer lost under the original game.
test('The Witcher 3 Remastered: its patch posts make PS5 updates with notes under its own game, and a sale post makes none', async () => {
  const at = (n: number) => new Date(Date.now() - n * 3600e3).toISOString()
  const { db } = await ingest({
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=292030&': steamNews([
      { gid: 'w1', title: 'Patch 5.02 for The Witcher 3: Wild Hunt \u2014 Remastered is live!', date: at(20), contents: 'Gameplay\nFixed an issue where merchants could not be used.\nFixed a crash on load.\nUI\nFixed a progress bar.', tags: ['patchnotes'] },
      { gid: 'w2', title: 'Remastered is on sale this weekend', date: at(10), contents: 'Save 20% on the Remastered.' },
    ]),
  })
  const ids = releasesOf(db, 'witcher-3-remastered')
  assert.equal(ids.length, 1, `one patch release (${ids})`)
  assert.ok(store.getRelease(db, ids[0]!)!.notes.some((n) => n.items.length >= 2), 'the patch notes are kept')
  assert.ok(ps5Of(db, ids[0]!), 'it is a PS5 update row')
  // Quinn, #847: both Witcher 3 entries read one Steam feed; the original game must not also carry the Remastered patches.
  assert.deepEqual(releasesOf(db, 'witcher-3'), [], 'no Remastered release lands under the original witcher-3')
})

// Quinn, #601: a Steam patch is taken as out on PS5 unless the game is marked steamIsPcPort, so the older Ubisoft games (no PS5 build
// of their own, PC installer and launcher updates) are marked, and the live-service ones only make releases from patch-note titles.
test('Steam posts of the old Ubisoft games make PC rows and no PS5 row; live-service games make PS5 rows from patch posts only', async () => {
  const at = (n: number) => new Date(Date.now() - n * 3600e3).toISOString()
  const steam = (app: string, items: Parameters<typeof steamNews>[0]) => [`https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=${app}&`, steamNews(items)] as const
  const { db } = await ingest(
    Object.fromEntries([
      steam('812140', [{ gid: 'o1', title: 'Installer update', date: at(30), contents: 'The Ubisoft Connect installer was updated for PC.', tags: ['patchnotes'] }, { gid: 'o2', title: "Assassin's Creed Odyssey - 1.3.0 Patch Notes", date: at(20), contents: 'Fixed a crash.', tags: ['patchnotes'] }]),
      steam('252950', [{ gid: 'r1', title: 'Rocket League S24 Patch Notes v2.76', date: at(30), contents: 'Fixed a crash.', tags: ['patchnotes'] }, { gid: 'r2', title: 'Rocket League Heads to the Streets in Season 24', date: at(20), contents: 'A new season trailer.' }]),
    ]),
  )
  const odyssey = releasesOf(db, 'assassins-creed-odyssey')
  assert.ok(odyssey.length > 0, 'its patch notes are still releases (PC rows)')
  for (const id of odyssey) assert.equal(ps5Of(db, id), undefined, `${id}: a PC-only post must not create a PS5 row`)
  const rl = releasesOf(db, 'rocket-league')
  assert.deepEqual(rl, ['rocket-league@2.76'], 'only the patch-notes post is a release')
  assert.equal(ps5Of(db, rl[0]!)!.verification, 'assumed', 'never official from a Steam post')
})

test('every registry game on a Steam source with no PS5 release is either a PC port or patch-only (nothing assumes PS5 for a game we cannot place on PS5)', () => {
  const noPs5 = ['assassins-creed-odyssey', 'assassins-creed-origins', 'assassins-creed-unity', 'assassins-creed-syndicate', 'far-cry-5', 'far-cry-4', 'far-cry-primal', 'far-cry-new-dawn', 'the-division', 'ghost-recon-wildlands', 'ghost-recon-breakpoint']
  for (const g of noPs5) assert.equal(registry.games[g]!.steamIsPcPort, true, g)
  for (const g of ['rocket-league', 'the-division-2', 'for-honor', 'the-crew-2']) assert.ok(registry.games[g]!.sources.filter((s) => s.kind === 'steamNews').every((s) => s.patchOnly && s.titleMatch), g)
})

// bug-059 backfill: scoped to one game (Quinn's condition), nothing else is polled, and no shared press feed is read.
test('a backfill with games set reads only those games', async () => {
  const at = new Date(Date.now() - 20 * 3600e3).toISOString()
  const db = openDb(':memory:')
  const deps = {
    db,
    fetchFn: fakeFetch({
      'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=252950&': steamNews([{ gid: 'r1', title: 'Rocket League S24 Patch Notes v2.76', date: at, contents: 'Fixed a crash.', tags: ['patchnotes'] }]),
      'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=2221490&': steamNews([{ gid: 'd1', title: 'Title Update Y7S3.3', date: at, contents: 'Fixed a crash.', tags: ['patchnotes'] }]),
    }),
    igdb: null,
  }
  await seedGames(deps)
  const summary = await runIngest(deps, { force: true, until: '2020-01-01T00:00:00.000Z', games: ['rocket-league'] })
  assert.deepEqual(releasesOf(db, 'rocket-league'), ['rocket-league@2.76'])
  assert.deepEqual(releasesOf(db, 'the-division-2'), [], 'a game outside the list is not polled')
  assert.deepEqual(summary.polled.filter((id) => !id.startsWith('rocket-league')), [], 'only the named game\'s sources were read')
})

// The derived registry took Blade Assault's playtest app (1426470) and an unlisted app (4184360) from IGDB; Steam refuses both (403/404), so
// those two games had no readable source. The hand entries below point at the real store apps and win over the derived rows.
test('Blade Assault and Peace Walker Master Collection read their real Steam apps, not the refused ones', () => {
  const blade = registry.games['blade-assault-207392']!.sources[0]!
  const walker = registry.games['metal-gear-solid-peace-walker-master-collection-version-391792']!.sources[0]!
  assert.match(blade.url, /\/app\/1367300\//)
  assert.match(walker.url, /\/app\/2492660\//)
})

test('a repair-only backfill creates no release from a post it has not made one for', async () => {
  const at = new Date(Date.now() - 20 * 3600e3).toISOString()
  const db = openDb(':memory:')
  const deps = { db, fetchFn: fakeFetch({ 'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=252950&': steamNews([{ gid: 'r1', title: 'Rocket League S24 Patch Notes v2.76', date: at, contents: 'Fixed a crash.', tags: ['patchnotes'] }]) }), igdb: null }
  await seedGames(deps)
  await runIngest(deps, { force: true, until: '2020-01-01T00:00:00.000Z', games: ['rocket-league'], noNewReleases: true })
  assert.deepEqual(releasesOf(db, 'rocket-league'), [])
  await runIngest(deps, { force: true, until: '2020-01-01T00:00:00.000Z', games: ['rocket-league'] })
  assert.deepEqual(releasesOf(db, 'rocket-league'), ['rocket-league@2.76'], 'without the flag the same post makes its release')
})

test('a known console build fills an empty PS5 version as reported, and a post number is never overwritten', async () => {
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  for (const key of ['1.1', '1.2']) {
    const { id } = store.upsertRelease(db, { gameId: 'dawnwalker', versionKey: key, displayName: `Update ${key}`, kind: 'major', kindBasis: 'inferred', announcedAt: '2026-11-13T16:30:00.000Z', notes: [], sourceId: 'x' })
    store.upsertPlatform(db, id, 'ps5', { status: 'live', verification: 'reported', version: key === '1.1' ? store.field('01.006.001', 'official', 'studio') : null })
  }
  assert.equal(store.applyKnownBuilds(db, { dawnwalker: { '1.1': '01.006.000', '1.2': '01.007.000' } }), 1)
  assert.equal(ps5Of(db, 'dawnwalker@1.2')?.version?.value, '01.007.000')
  assert.equal(ps5Of(db, 'dawnwalker@1.2')?.version?.verification, 'reported')
  assert.equal(ps5Of(db, 'dawnwalker@1.1')?.version?.value, '01.006.001', 'a number from a post stays')
  assert.equal(store.applyKnownBuilds(db, { dawnwalker: { '1.2': '01.007.000' } }), 0)
})

const bandaiFx = (n: string) => readFileSync(new URL(`./fixtures/${n}`, import.meta.url), 'utf8')
const bandaiRoutes = (art12: string, art11: string) => ({
  'https://www.bandainamcoent.com/games/dawnwalker': bandaiFx('bandai-dawnwalker-game.html'),
  'https://www.bandainamcoent.com/news/the-blood-of-dawnwalker-update-1-2': art12,
  'https://www.bandainamcoent.com/news/the-blood-of-dawnwalker-update-1-1': art11,
})
const art11 = () => bandaiFx('bandai-dawnwalker-update-1-2.html').replace(/Update 1\.2/g, 'Update 1.1').replace('2026-11-17', '2026-10-22')

test('Bandai Namco game page: the update article is dated by its own publish time and counts as official on PS5', async () => {
  const game = bandaiFx('bandai-dawnwalker-game.html')
  assert.deepEqual(bandaiUpdateLinks(game, 'https://www.bandainamcoent.com/games/dawnwalker').map((u) => u.split('/').pop()), ['the-blood-of-dawnwalker-update-1-1', 'the-blood-of-dawnwalker-update-1-2'])
  const post = parseBandaiArticle('dawnwalker-bandai-news', 'https://www.bandainamcoent.com/news/the-blood-of-dawnwalker-update-1-2', bandaiFx('bandai-dawnwalker-update-1-2.html'))!
  assert.equal(post.title, 'The Blood of Dawnwalker - Update 1.2')
  assert.equal(post.publishedAt, '2026-11-17T08:00:00.000Z')
  assert.match(post.body, /out now on PC, PlayStation 5/)
})

test('Bandai Namco news page: absolute article links count too (Dragon Ball: Sparking! ZERO)', () => {
  // The game's own news page links by absolute URL, newest first; articles that are not updates are left out.
  const page = ['dragon-ball-sparking-zero-update-notice-december-1-2026', 'dragon-ball-sparking-zero-climb-the-tower-of-power', 'dragon-ball-sparking-zero-patch-note-september-22-2025']
    .map((slug) => `<a class="card" href="https://www.bandainamcoent.com/news/${slug}"><!----></a>`).join('') + '<a href="https://example.com/news/other-game-update-1">x</a>'
  assert.deepEqual(bandaiUpdateLinks(page, 'https://www.bandainamcoent.com/games/dragon-ball-sparking-zero/news').map((u) => u.split('/').pop()), ['dragon-ball-sparking-zero-update-notice-december-1-2026', 'dragon-ball-sparking-zero-patch-note-september-22-2025'])
})

test('Bandai notice that gives a later time is official on PS5 from that time, not the post time (Dragon Ball: Sparking! ZERO)', async () => {
  const db = openDb(':memory:')
  const game = 'dragon-ball-sparking-zero-279634'
  const art = 'https://www.bandainamcoent.com/news/dragon-ball-sparking-zero-update-notice-september-4-2026'
  const deps = {
    db,
    igdb: null,
    fetchFn: fakeFetch({
      'https://www.bandainamcoent.com/games/dragon-ball-sparking-zero/news': `<a class="card" href="${art}"><!----></a>`,
      [art]: '<title>DRAGON BALL: Sparking! ZERO - Update Notice September 4, 2026 | Bandai Namco</title><script>{"datePublished":"2026-09-03T07:00:00.000Z"}</script>' +
        '<bnea-ui-article-body><p>An update will be implemented starting from September 4, 2026 8:00 (UTC) .</p><p>Maintenance is planning from September 4 7:50 to 9:00 (UTC) in conjunction with the update .</p>' +
        '<p>Target Platforms: PlayStation 5, Xbox Series X|S, PC</p><h3>Other</h3><ul><li>Improved overall game stability.</li></ul></bnea-ui-article-body>',
    }),
  }
  await seedGames(deps)
  await runIngest(deps, { force: true, games: [game] })
  // Held announced until the stated time, then taken live by promoteStated in the same run (the time has passed): dated 4 Sep 08:00, not the 3 Sep post.
  const ps5 = ps5Of(db, `${game}@major-2026-09-03`)!
  assert.deepEqual([ps5.status, ps5.verification, ps5.liveAt?.verification, ps5.liveAt?.value], ['live', 'official', 'official', '2026-09-04T08:00:00.000Z'])
})

test('Bandai post for 1.2 replaces the reported 13 Nov date with the official 17 Nov one; newest stays 1.2 and nothing is pushed again', async () => {
  const db = openDb(':memory:')
  const deps = { db, fetchFn: fakeFetch(bandaiRoutes(bandaiFx('bandai-dawnwalker-update-1-2.html'), art11())), igdb: null }
  await seedGames(deps)
  // What the feed held before: a press report dated 13 Nov (a "coming next week" article, not the release), already alerted.
  const { id } = store.upsertRelease(db, { gameId: 'dawnwalker', versionKey: '1.2', displayName: 'Update 1.2', kind: 'major', kindBasis: 'inferred', announcedAt: '2026-11-13T16:30:00.000Z', notes: [], sourceId: 'pushsquare' })
  store.upsertPlatform(db, id, 'ps5', { status: 'live', verification: 'reported', liveAt: store.field('2026-11-13T16:30:00.000Z', 'reported', 'pushsquare') })
  db.prepare("UPDATE platform_releases SET pushed_at = '2026-11-17T10:24:19.374Z' WHERE release_id = ?").run(id)
  await runIngest(deps, { force: true, games: ['dawnwalker'] })
  const ps5 = ps5Of(db, 'dawnwalker@1.2')!
  assert.deepEqual([ps5.status, ps5.verification, ps5.liveAt?.verification, ps5.liveAt?.value], ['live', 'official', 'official', '2026-11-17T08:00:00.000Z'])
  const rel = db.prepare("SELECT version_key, announced_at FROM releases WHERE game_id = 'dawnwalker' ORDER BY announced_at DESC").all() as { version_key: string; announced_at: string }[]
  assert.equal(rel[0]!.version_key, '1.2', 'newest update is still 1.2')
  assert.equal(rel[0]!.announced_at, '2026-11-17T08:00:00.000Z')
  assert.equal(queueNewPs5(db, { maxAgeHours: 72 }).jobs.length, 0, 'already pushed, and the 1.1 post is a month old: nothing is sent')
})

test('a Bandai post that says PC only makes no PS5 row, and a PC-only hotfix carries no PS5 signal', async () => {
  const pcOnly = (title: string) => bandaiFx('bandai-dawnwalker-update-1-2.html').replace(/Update 1\.2/g, title).replace(/out now on PC, PlayStation 5, and Xbox Series X\|S/, 'out now on PC only')
  const db = openDb(':memory:')
  const deps = { db, fetchFn: fakeFetch(bandaiRoutes(pcOnly('Update 1.2'), pcOnly('Hotfix 1.1.1 (PC only)'))), igdb: null }
  await seedGames(deps)
  await runIngest(deps, { force: true, games: ['dawnwalker'] })
  assert.equal(ps5Of(db, 'dawnwalker@1.2'), undefined, 'PC-only 1.2 has no PS5 row')
  assert.equal(ps5Of(db, 'dawnwalker@1.1.1'), undefined, 'a PC-only hotfix has no PS5 row')
})

test('moving a release date to the official PS5 time sends no alert for an old update that was never pushed, and a lagging console is not a wrong date', async () => {
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  const make = (key: string, announced: string, ps5Live: string, pushed: boolean) => {
    const { id } = store.upsertRelease(db, { gameId: 'dawnwalker', versionKey: key, displayName: `Update ${key}`, kind: 'major', kindBasis: 'inferred', announcedAt: announced, notes: [], sourceId: 'pushsquare' })
    store.upsertPlatform(db, id, 'ps5', { status: 'live', verification: 'official', liveAt: store.field(ps5Live, 'official', 'dawnwalker-bandai-news') })
    if (pushed) db.prepare("UPDATE platform_releases SET pushed_at = '2026-01-01T00:00:00.000Z' WHERE release_id = ?").run(id)
    return id
  }
  const old = make('0.9', '2026-08-01T10:00:00.000Z', '2026-09-05T08:00:00.000Z', false)
  const lag = make('0.8', '2026-01-31T10:00:00.000Z', '2026-08-12T08:00:00.000Z', true)
  const before = queueNewPs5(db, { maxAgeHours: 72 }).jobs.length
  store.preferOfficialDate(db, old)
  store.preferOfficialDate(db, lag)
  const date = (id: string) => (db.prepare('SELECT announced_at a FROM releases WHERE id = ?').get(id) as { a: string }).a
  assert.equal(date(old), '2026-08-01T10:00:00.000Z', 'a five-week gap is a lagging console, not a press error: unchanged')
  assert.equal(date(lag), '2026-01-31T10:00:00.000Z')
  const near = make('0.7', '2026-09-01T10:00:00.000Z', '2026-09-05T08:00:00.000Z', false)
  store.preferOfficialDate(db, near)
  assert.equal(date(near), '2026-09-05T08:00:00.000Z', 'four days later, backed by no official time: moved')
  assert.equal(queueNewPs5(db, { maxAgeHours: 72 }).jobs.length, before, 'the move changes no alert: the 72 h and 30-day guards read the PS5 live time')
  assert.equal(before, 0)
})

// s-07-source-on-add-backend: one IGDB game through the Feed.
test('a one-game check finds the game on IGDB, reads its Steam news, and records what it found', async () => {
  const { checkOneGame } = await import('../src/ingest/checkOne.ts')
  const at = new Date(Date.now() - 20 * 3600e3).toISOString()
  const db = openDb(':memory:')
  const igdb = { async byId(id: number) { return id === 555 ? { igdbId: 555, name: 'Brand New Game', coverImageId: 'cc1', artworkImageId: '', ps5Release: '2026-01-01', ps5ReleasePrecision: null, steamAppId: 4242 } : id === 556 ? { igdbId: 556, name: 'No Steam Game', steamAppId: null } : null } } as never
  const deps = { db, igdb, fetchFn: fakeFetch({ 'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=4242&': steamNews([{ gid: 'p1', title: 'Patch 1.2 notes', date: at, contents: 'Fixed a crash.', tags: ['patchnotes'] }]) }) }
  await seedGames({ ...deps, igdb: null })
  const r = await checkOneGame(deps, 555)
  assert.deepEqual([r.status, r.releases], ['polled', 1])
  assert.equal((db.prepare('SELECT status FROM source_checks WHERE igdb_id = 555').get() as { status: string }).status, 'polled')
  assert.equal((await checkOneGame(deps, 556)).status, 'no-source')
  assert.equal((await checkOneGame(deps, 557)).status, 'unknown')
  assert.deepEqual(store.sourceChecks(db).map((c) => [c.igdbId, c.status]).sort(), [[555, 'polled'], [556, 'no-source'], [557, 'unknown']])
  // A later derivation that does not list the game must not retire it.
  assert.equal(store.retireAutoGames(db, new Set()), 0)
})

test('a one-game export rewrites only that game, its index entry, latest and the check record; the rest of the feed is untouched', async () => {
  const { exportStatic, exportOneGame } = await import('../src/export.ts')
  const { mkdtempSync, readFileSync, writeFileSync } = await import('node:fs')
  const { tmpdir } = await import('node:os')
  const { join } = await import('node:path')
  const at = new Date(Date.now() - 20 * 3600e3).toISOString()
  const db = openDb(':memory:')
  const deps = { db, igdb: null, fetchFn: fakeFetch({ 'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=252950&': steamNews([{ gid: 'r1', title: 'Rocket League S24 Patch Notes v2.76', date: at, contents: 'Fixed a crash.', tags: ['patchnotes'] }]) }) }
  await seedGames(deps)
  await runIngest(deps, { force: true, games: ['rocket-league'] })
  const dir = mkdtempSync(join(tmpdir(), 'one-'))
  exportStatic(db, dir)
  const other = join(dir, 'v1/games/dawnwalker.json')
  writeFileSync(other, 'SENTINEL') // a full export would rewrite this
  const before = JSON.parse(readFileSync(join(dir, 'v1/index.json'), 'utf8')).games.length
  store.recordSourceCheck(db, { igdbId: 9, gameId: null, name: 'X', status: 'no-source', releases: 0 })
  assert.equal(exportOneGame(db, dir, 'rocket-league'), true)
  assert.equal(readFileSync(other, 'utf8'), 'SENTINEL')
  const idx = JSON.parse(readFileSync(join(dir, 'v1/index.json'), 'utf8')).games
  assert.equal(idx.length, before)
  assert.deepEqual(idx.map((g: { id: string }) => g.id), [...idx.map((g: { id: string }) => g.id)].sort())
  assert.equal(idx.find((g: { id: string }) => g.id === 'rocket-league').releaseCount, 1)
  assert.equal(JSON.parse(readFileSync(join(dir, 'v1/source-checks.json'), 'utf8')).checks[0].status, 'no-source')
  const full = mkdtempSync(join(tmpdir(), 'full-'))
  exportStatic(db, full)
  for (const f of ['index.json', 'latest.json', 'games/rocket-league.json']) assert.equal(readFileSync(join(dir, 'v1', f), 'utf8'), readFileSync(join(full, 'v1', f), 'utf8'), `${f} is what a full export writes`)
  assert.equal(exportOneGame(db, join(dir, 'nowhere'), 'rocket-league'), false, 'no index to build on: the caller exports everything')
})

test('a sentence in a heading tag is the post\'s text, not a heading: a post of only such lines still has notes (data-notes-coverage-all-games)', () => {
  const sections = extractNotes('[h2]Thank you for playing. The new patch version 1.0.5 has been released to fix some issues.[/h2]\n[h3]Collect all of your favorite pirates and craft badges![/h3]\n[h2]Bug Fixes[/h2][list][*]Fixed a crash[/list]')
  assert.deepEqual(sections.map((s) => [s.title, s.items.map((i) => i.text)]), [['Changes', ['Thank you for playing. The new patch version 1.0.5 has been released to fix some issues.', 'Collect all of your favorite pirates and craft badges!']], ['Bug Fixes', ['Fixed a crash']]])
})

// Call of Duty: Activision's patch-notes pages (callofduty.com/patchnotes), one living page per season. The page fixtures are
// invented text laid out the way the live pages were on 30 Nov 2026 (their markup, anchors, headings and contents lines); none
// of Activision's text is in the repo. The sitemap fixture lists real page addresses only.
const codFx = (n: string) => readFileSync(new URL(`./fixtures/${n}`, import.meta.url), 'utf8')
const COD = 'https://www.callofduty.com/patchnotes/'
const codPosts = (fixture: string, path: string) => parseCodPatchNotes('cod', COD + path, codFx(fixture))

test('Call of Duty sitemap: each game takes its own pages, newest first, without other-language copies or .html twins', () => {
  const sm = codFx('cod-sitemap.xml')
  const pick = (slug: string) => codPatchLinks(sm, 'https://www.callofduty.com/sitemap.xml', slug).map((u) => u.slice(COD.length))
  assert.deepEqual(pick('-modern-warfare-4-'), [
    '2026/11/call-of-duty-modern-warfare-4-season-1-patch-notes',
    '2026/10/call-of-duty-modern-warfare-4-launch-patch-notes',
    '2026/08/call-of-duty-modern-warfare-4-beta-patch-notes',
  ])
  assert.deepEqual(pick('-black-ops-6-|/bo6-preseason-'), [
    '2025/10/call-of-duty-black-ops-6-season-06-patch-notes',
    '2025/08/call-of-duty-black-ops-6-season-05-patch-notes',
    '2024/10/bo6-preseason-patch-notes',
  ])
  assert.deepEqual(pick('-modern-warfare-iii-'), ['2023/12/call-of-duty-modern-warfare-iii-season-1-patch-notes'])
  assert.deepEqual(pick('-warzone-'), ['2026/11/call-of-duty-mw4-warzone-season-1-patch-notes', '2026/09/call-of-duty-bo7-warzone-season-06-patch-notes'])
  // Each registered game's pattern matches what the test above expects of it.
  const slugs = Object.fromEntries(Object.values(registry.games).flatMap((g) => g.sources).filter((s) => s.kind === 'codPatchNotes').map((s) => [s.id, s.slugMatch]))
  assert.equal(slugs['cod-bo6-patch-notes'], '-black-ops-6-|/bo6-preseason-')
  assert.equal(slugs['cod-warzone-patch-notes'], '-warzone-')
})

test('Call of Duty page: one post per dated block, dated by its heading, with its notes and nothing after the page ends', () => {
  const posts = codPosts('cod-mw4-season-1.html', '2026/11/call-of-duty-modern-warfare-4-season-1-patch-notes')
  assert.deepEqual(posts.map((p) => p.publishedAt.slice(0, 10)), ['2026-11-23', '2026-11-19', '2026-11-16', '2026-11-13', '2026-11-12', '2026-11-11', '2026-11-10', '2026-11-07', '2026-11-06', '2026-11-05'])
  const [nov23] = posts
  assert.equal(nov23!.title, 'Season 1 patch notes, November 23')
  assert.equal(nov23!.url, `${COD}2026/11/call-of-duty-modern-warfare-4-season-1-patch-notes#nov23`)
  assert.equal(nov23!.postId, `${COD}2026/11/call-of-duty-modern-warfare-4-season-1-patch-notes#2026-11-23`, 'keyed by its date, not the page\'s anchor names')
  for (const p of posts) {
    const notes = extractNotes(p.body)
    assert.ok(notes.reduce((n, s) => n + s.items.length, 0) > 0, `${p.title} has notes`)
    assert.ok(!notes.some((s) => /^(?:\w+ )?\w+ \d{1,2}(st|nd|rd|th)?, \d{4}$/.test(s.title)), `${p.title}: the date heading is not a section`)
  }
  // Mode headings (GLOBAL, MULTIPLAYER, DMZ) stay inside their day; the season's "Additional November 5 Updates" and intro are one day.
  assert.ok(posts.filter((p) => p.publishedAt.startsWith('2026-11-05')).length === 1)
  assert.ok(!posts.at(-1)!.body.includes('Related Articles'), 'the page ends at Related Articles')
})

test('Call of Duty page: a date only in an anchor id or the contents line, weekday headings, and the season opening on its first day', () => {
  // Black Ops 7: "oct14" sits on a MULTIPLAYER heading; "sep16" on "Welcome to Season 06", which the contents line calls "Overview".
  const bo7 = codPosts('cod-bo7-season-06.html', '2026/09/call-of-duty-black-ops-7-season-06-patch-notes')
  assert.deepEqual(bo7.map((p) => p.publishedAt.slice(0, 10)), ['2026-10-14', '2026-10-07', '2026-09-30', '2026-09-24', '2026-09-16'])
  assert.equal(extractNotes(bo7.at(-1)!.body)[0]!.title, 'Welcome to Season 06')
  // Warzone: "WEDNESDAY SEPTEMBER 16" with no year takes the page's; the heading's words beat its stale "aug19" anchor.
  const wz = codPosts('cod-bo7-warzone-season-06.html', '2026/09/call-of-duty-bo7-warzone-season-06-patch-notes')
  assert.deepEqual(wz.map((p) => p.publishedAt.slice(0, 10)), ['2026-10-14', '2026-10-07', '2026-09-30', '2026-09-24', '2026-09-16'])
  // Modern Warfare III: days marked by ids on blocks ("sep24global", "sep24mp", "sep24zm") make one post each; the undated
  // "Welcome to Season 6" joins the season's first day.
  const mw3 = codPosts('cod-mw3-season-6.html', '2024/09/call-of-duty-modern-warfare-iii-season-6-patch-notes')
  assert.deepEqual(mw3.map((p) => p.publishedAt.slice(0, 10)), ['2024-10-25', '2024-10-21', '2024-10-01', '2024-09-24', '2024-09-19', '2024-09-18'])
  assert.ok(extractNotes(mw3.at(-1)!.body).some((s) => s.title === 'Welcome to Season 6'))
})

const codPage = (body: string) => `<h1>Call of Duty: Black Ops 7 Season 01 Patch Notes</h1>${body}<h2>Related Articles</h2><p>Other news</p>`
const LATE = new Date('2027-06-01T00:00:00Z')

test('Call of Duty page: a date with no year takes the season\'s year across the new year, both ways; a page with no dated block gives nothing', () => {
  const days = (path: string, body: string) => parseCodPatchNotes('cod', `${COD}${path}`, codPage(body), LATE).map((p) => p.publishedAt.slice(0, 10))
  const blocks = '<h2>January 8</h2><ul><li>Fixed a crash.</li></ul><h2>December 18</h2><ul><li>Welcome.</li></ul>'
  // A page filed in December: its "January 8" is the next year's.
  assert.deepEqual(days('2025/12/call-of-duty-black-ops-7-season-01-patch-notes', blocks), ['2026-01-08', '2025-12-18'])
  // A page filed in January: its "December 18" is the year before, not eleven months ahead.
  assert.deepEqual(days('2026/01/call-of-duty-black-ops-7-season-01-patch-notes', blocks), ['2026-01-08', '2025-12-18'])
  // Months near the page's own keep its year either way.
  assert.deepEqual(days('2026/01/x', '<h2>February 3</h2><ul><li>A fix.</li></ul><h2>January 2</h2><ul><li>A fix.</li></ul>'), ['2026-02-03', '2026-01-02'])
  assert.deepEqual(days('2025/12/x', '<h2>November 28</h2><ul><li>A fix.</li></ul>'), ['2025-11-28'])
  const titled = parseCodPatchNotes('cod', `${COD}2025/12/call-of-duty-black-ops-7-season-01-patch-notes`, codPage(blocks), LATE)
  assert.equal(titled[0]!.title, 'Season 01 patch notes, January 8')
  assert.deepEqual(parseCodPatchNotes('cod', `${COD}2025/12/x`, codPage('<h2>MULTIPLAYER</h2><ul><li>A change.</li></ul>'), LATE), [])
})

test('Call of Duty page: a dated block still ahead is never an update that is out; it is left out, and later blocks are kept', () => {
  const body = '<h2>December 31, 2026</h2><ul><li>Not out yet.</li></ul><h2>November 30, 2026</h2><ul><li>Out today.</li></ul><h2>November 2, 2026</h2><ul><li>Out earlier.</li></ul>'
  const days = (now: string) => parseCodPatchNotes('cod', `${COD}2026/11/x`, codPage(body), new Date(now)).map((p) => p.publishedAt.slice(0, 10))
  assert.deepEqual(days('2026-11-30T08:00:00Z'), ['2026-11-30', '2026-11-02'], 'today counts; the 31 December block does not')
  assert.deepEqual(days('2026-11-29T23:00:00Z'), ['2026-11-02'])
  assert.deepEqual(days('2027-01-01T00:00:00Z'), ['2026-12-31', '2026-11-30', '2026-11-02'], 'once its day comes it is read')
})

test('Call of Duty: every update on the page is a live PS5 release from an official source, pending like any post that does not say "live on PS5"; reading old pages sends no alert', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://www.callofduty.com/sitemap.xml': codFx('cod-sitemap.xml'),
    [`${COD}2026/09/call-of-duty-bo7-warzone-season-06-patch-notes`]: codFx('cod-bo7-warzone-season-06.html'),
  })
  await seedGames({ db, fetchFn, igdb: null })
  // The source is manual in production (see the next test); this one turns it on to check what a read would make.
  const src = registry.games['cod-warzone']!.sources.find((s) => s.kind === 'codPatchNotes')!
  src.fetch = 'auto'
  const summary = await runIngest({ db, fetchFn, igdb: null }, { force: true, games: ['cod-warzone'] }).finally(() => (src.fetch = 'manual'))
  assert.deepEqual(summary.errors, [], 'the newer page the fake site lacks is skipped, not an error')
  const ids = releasesOf(db, 'cod-warzone')
  assert.equal(ids.length, 5)
  for (const id of ids) {
    const ps5 = ps5Of(db, id)!
    assert.deepEqual([ps5.status, ps5.verification], ['live', 'pending'], id)
    assert.equal(ps5.version, null, 'no version is read from these pages')
  }
  assert.equal(queueNewPs5(db, { maxAgeHours: 72 }).jobs.length, 0, 'updates from September and October are too old to alert')
})

test('Call of Duty: callofduty.com refuses our reader\'s own identity, so its sources stay manual and nothing polls them', async () => {
  const cod = Object.values(registry.games).flatMap((g) => g.sources).filter((s) => s.kind === 'codPatchNotes')
  assert.equal(cod.length, 5)
  assert.ok(cod.every((s) => s.fetch === 'manual'))
  const db = openDb(':memory:')
  let asked = 0
  const fetchFn = (async (input: string | URL | Request) => {
    if (String(input instanceof Request ? input.url : input).includes('callofduty.com')) asked++
    return new Response('<html></html>')
  }) as typeof fetch
  await seedGames({ db, fetchFn, igdb: null })
  await runIngest({ db, fetchFn, igdb: null }, { force: true, games: ['cod-warzone', 'cod-bo7', 'cod-bo6', 'cod-mw3', 'cod-mw4'] })
  assert.equal(asked, 0)
})

test('Steam news API 403 for an app with no public news reads the store RSS instead of failing the source', async () => {
  const empty = '<?xml version="1.0"?><rss version="2.0"><channel><title>1 RSS Feed</title></channel></rss>'
  const withPost = '<?xml version="1.0"?><rss version="2.0"><channel><item><title>Patch 1.2 notes</title><link>https://store.steampowered.com/news/app/2/view/9</link><guid>9</guid><pubDate>Mon, 02 Nov 2026 12:00:00 GMT</pubDate><description>Fixes.</description></item></channel></rss>'
  const f = (xml: string) => (async (input: string | URL | Request) => {
    const url = String(input instanceof Request ? input.url : input)
    return url.includes('api.steampowered.com') ? new Response('{}', { status: 403 }) : new Response(xml, { headers: { 'content-type': 'application/xml' } })
  }) as FetchFn
  const src = { id: 'steam-2', kind: 'steamNews', url: 'https://store.steampowered.com/feeds/news/app/2/', platforms: ['pc'], trust: 'official', fetch: 'auto', ps5Signal: 'explicit' } as SourceDef
  assert.deepEqual(await fetchPosts(f(empty), src), [])
  const posts = await fetchPosts(f(withPost), src)
  assert.equal(posts.length, 1)
  assert.equal(posts[0]!.title, 'Patch 1.2 notes')
  assert.equal(posts[0]!.news, undefined)
})

test('a Steam store page among IGDB websites gives the app id when external games has none', () => {
  assert.equal(steamAppIdFromWebsites([{ url: 'https://puckoff.com' }, { url: 'https://store.steampowered.com/app/1765990/PUCKOFF_Reloaded/' }]), 1765990)
  assert.equal(steamAppIdFromWebsites([{ url: 'https://example.com' }]), null)
  assert.equal(steamAppIdFromWebsites(undefined), null)
})

test('steam-links.json: every entry names a numeric Steam app id', async () => {
  const links = (await import('../src/sources/steam-links.json', { with: { type: 'json' } })).default as Record<string, { steamAppId?: number }>
  for (const [igdbId, v] of Object.entries(links)) if (!igdbId.startsWith('$')) assert.ok(Number.isInteger(v.steamAppId) && v.steamAppId! > 0, `${igdbId} needs a steamAppId`)
  assert.equal(links['416447']!.steamAppId, 1765990)
})

// feed-gap-batch-1: Path of Exile's own PlayStation patch notes board. Fixtures are trimmed from the live board and thread.
test('Path of Exile: the PlayStation notes board lists patch threads; the first post is the notes, dated by the zone the page declares', () => {
  const fx = (n: string) => readFileSync(new URL(`./fixtures/${n}`, import.meta.url), 'utf8')
  const links = poeForumLinks(fx('poe-ps4-patch-notes.html'), 'https://www.pathofexile.com/forum/view-forum/ps4-patch-notes')
  assert.equal(links[0]!.title, '3.30.0e Patch Notes')
  assert.equal(links[0]!.url, 'https://www.pathofexile.com/forum/view-thread/4021251')
  assert.deepEqual(links.map((l) => l.title), ['3.30.0e Patch Notes', '3.30.0d Patch Notes', '3.30.0c Patch Notes'])
  const post = parsePoeThread('path-of-exile-ps-forum', links[0]!.url, links[0]!.title, fx('poe-ps4-thread-3-30-0e.html'))!
  assert.equal(post.publishedAt, '2026-11-29T23:28:11.000Z')
  assert.match(post.body, /Fixed Vaal Vessels in Maps/)
  assert.equal(parsePoeThread('x', 'https://x/', 't', '<html></html>'), null)
  // Chicago is UTC-6 in winter and UTC-5 in summer; 9:30 PM there is the next UTC day.
  assert.equal(new Date(zonedTime('Nov 19, 2026, 9:30:27 PM', 'America/Chicago')).toISOString(), '2026-11-20T03:30:27.000Z')
  assert.equal(new Date(zonedTime('Jul 4, 2026, 12:05:00 AM', 'America/Chicago')).toISOString(), '2026-07-04T05:05:00.000Z')
  assert.ok(Number.isNaN(zonedTime('Nov 19, 2026, 9:30:27 PM', 'Not/AZone')))
})

test('Path of Exile board through the pipeline: a live PS5 row from the official board, pending until a post says live, with notes', async () => {
  const fx = (n: string) => readFileSync(new URL(`./fixtures/${n}`, import.meta.url), 'utf8')
  const board = fx('poe-ps4-patch-notes.html')
  const routes: Record<string, string> = { 'https://www.pathofexile.com/forum/view-forum/ps4-patch-notes': board }
  for (const m of board.matchAll(/\/forum\/view-thread\/(\d+)/g)) routes[`https://www.pathofexile.com/forum/view-thread/${m[1]}`] = fx('poe-ps4-thread-3-30-0e.html')
  const { db } = await ingest(routes)
  const ids = releasesOf(db, 'path-of-exile')
  assert.deepEqual(ids, ['path-of-exile@3.30.0c', 'path-of-exile@3.30.0d', 'path-of-exile@3.30.0e'])
  const rel = store.getRelease(db, 'path-of-exile@3.30.0e')!
  const ps5 = rel.platforms.find((p) => p.platform === 'ps5')!
  // The board says nothing like "live on PS5", so the row is live from the post but its tag stays pending, exactly like Call of Duty's own page.
  assert.equal(ps5.status, 'live')
  assert.equal(ps5.verification, 'pending')
  assert.equal(ps5.liveAt?.value, '2026-11-29T23:28:11.000Z')
  assert.equal(rel.platforms.length, 1)
  assert.ok(!(rel as { ps4?: boolean }).ps4, 'not labelled a PS4 update here')
  assert.ok(rel.notes.some((sec) => sec.items.length), 'the notes are kept')
})

// core-ubisoft-news-route: Ubisoft's own pages. Fixtures are the real Wildlands game page and Last Rites article (3 Dec 2026),
// trimmed to the page-data rows the reader uses.
const ubiFx = (n: string) => readFileSync(new URL(`./fixtures/${n}`, import.meta.url), 'utf8')
// An article page with no notes (the Predator teaser), in the same page-data shape.
const ubiTeaser = () => {
  const md = '# The Predator Returns!\n\nHunt or be hunted with the return of the Predator mission.'
  return `<script>self.__next_f.push([1,${JSON.stringify(`0:null\n2c:T${Buffer.byteLength(md).toString(16)},${md}\n1:null\n`)}])</script>`
}
const ubiRoutes = () => ({
  'https://www.ubisoft.com/en-us/games/tom-clancys-ghost-recon-wildlands': ubiFx('ubisoft-wildlands-game.html'),
  'https://www.ubisoft.com/en-us/news/ignt.62412': ubiFx('ubisoft-wildlands-last-rites.html'),
  'https://www.ubisoft.com/en-us/news/ignt.62457': ubiTeaser(),
})

test('Ubisoft game page: its news items are read from the page data, dated in UTC, newest first', () => {
  const items = ubisoftNewsItems(ubiFx('ubisoft-wildlands-game.html'))
  assert.deepEqual(
    items.map((i) => [i.newsId, i.title, i.publishedAt, i.newsType, i.tags]),
    [
      ['ignt.62457', 'The Predator Returns!', '2026-08-09T16:00:00.000Z', 'Season update', ['GHOST RECON WILDLANDS']],
      ['ignt.62412', 'Ghost Recon Wildlands: Last Rites', '2026-08-06T16:42:00.000Z', 'Season update', ['GHOST RECON WILDLANDS']],
    ],
  )
})

test('Ubisoft article: the notes start at its Patch Notes heading, with Markdown headings, items and no images', () => {
  const md = ubisoftArticleMarkdown(ubiFx('ubisoft-wildlands-last-rites.html'))
  assert.ok(md.startsWith('## Patch Notes'), 'the marketing copy before the notes is not notes')
  assert.ok(!/!\[|staticctf|article-video|^#{3}/m.test(md))
  const notes = extractNotes(md)
  assert.deepEqual(notes.map((n) => n.title).slice(0, 3), ['Missions', 'Gameplay & User Experience', 'Store'])
  assert.ok(notes.flatMap((n) => n.items).some((i) => i.text === 'Added graphical options for playing in 4K/60FPS on current gen.'))
  // A nested item is an item of its own, not lost ("Added the ability to choose the number of AI teammates in your squad.").
  assert.ok(notes.flatMap((n) => n.items).some((i) => /number of AI teammates/.test(i.text)))
  // The real tail: "## See you again in Wildlands, Ghosts!", then "[X](https://x.com/GhostRecon)\\" and three more social links.
  // It is a sign-off, not notes, and no address may reach the notes (V-3).
  assert.ok(!/See you again|x\.com|https?:|\]\(/.test(md), md.slice(-300))
  assert.ok(!notes.some((n) => /See you again/.test(n.title)))
  assert.ok(!notes.flatMap((n) => n.items).some((i) => /https?:|\(\s*\)|\\/.test(i.text)))
})

test('Ubisoft article: a link keeps its words, and only a closing sign-off section is cut', () => {
  const page = (md: string) => `<script>self.__next_f.push([1,${JSON.stringify(`2c:T${Buffer.byteLength(md, 'utf8').toString(16)},${md}`)}])</script>`
  const body = '# Patch Notes\n\n## Fixes\n\n* Fixed a crash in the [Shooting Range](https://www.ubisoft.com/en-us/game/range).\n\n'
  const md = ubisoftArticleMarkdown(page(`${body}## Thanks for playing, Operators!\n\n[Discord](https://discord.gg/x)\\\n[X](https://x.com/y)\n`))
  assert.equal(md, '## Patch Notes\n\n## Fixes\n\n- Fixed a crash in the Shooting Range.')
  // A last section that is notes stays, even when an earlier heading is friendly.
  const kept = ubisoftArticleMarkdown(page(`${body}## Known Issues\n\n* Thanks to everyone who reported the lobby bug; a fix is coming.\n`))
  assert.ok(kept.endsWith('- Thanks to everyone who reported the lobby bug; a fix is coming.'))
  // Siege's real footer (ignt.64720): a rule, then two lines that are not notes.
  const siege = ubisoftArticleMarkdown(page(`${body}FIXED - Text Chat is still active after selecting Find Another Match.    \n\n<br>\n\n---\n\nJoin the discussion on [X](https://twitter.com/Rainbow6Game/) and [Discord](https://discord.gg/rainbow6).\n\nEncountering a bug? Report your experience with [Bug Reporter](https://www.ubisoft.com/en-us/game/rainbow-six/siege/bug-reporter).`))
  assert.ok(siege.endsWith('FIXED - Text Chat is still active after selecting Find Another Match.'), siege)
  // A rule between sections of notes is not a footer.
  assert.ok(ubisoftArticleMarkdown(page(`${body}---\n\n## Known Issues\n\n* Lobby can stall.\n`)).endsWith('- Lobby can stall.'))
})

test('Ubisoft news: an article with patch notes is a patch post, a teaser is a news headline, and only patch candidates are opened', async () => {
  const opened: string[] = []
  const routes = ubiRoutes()
  const fetchFn = (async (u: string | URL | Request, init?: RequestInit) => {
    opened.push(String(u))
    return fakeFetch(routes)(u, init)
  }) as FetchFn
  const s: SourceDef = { id: 'ghost-recon-wildlands-ubisoft-news', kind: 'ubisoftNews', url: 'https://www.ubisoft.com/en-us/games/tom-clancys-ghost-recon-wildlands', platforms: ['ps5', 'xboxSeries', 'pc'], trust: 'official', fetch: 'auto', ps5Signal: 'always' }
  const posts = await fetchPosts(fetchFn, s)
  assert.deepEqual(posts.map((p) => [p.postId, !!p.news, p.url]), [
    ['ignt.62457', true, 'https://www.ubisoft.com/en-us/news/ignt.62457'],
    ['ignt.62412', false, 'https://www.ubisoft.com/en-us/news/ignt.62412'],
  ])
  // The Predator teaser is a "Season update" too, so it is opened; its article has no notes, so it stays a headline.
  assert.equal(opened.filter((u) => u.includes('/en-us/news/')).length, 2)
})

test('Ubisoft shared news page: only items tagged with the game are taken, and one read serves every game in a run', async () => {
  const page = ubiFx('ubisoft-wildlands-game.html').replace(/GHOST RECON WILDLANDS/, 'RAINBOW SIX SIEGE')
  let reads = 0
  const fetchFn = (async (u: string | URL | Request) => {
    if (String(u) === 'https://www.ubisoft.com/en-us/news') reads++
    return fakeFetch({ 'https://www.ubisoft.com/en-us/news/ignt.62412': ubiFx('ubisoft-wildlands-last-rites.html'), 'https://www.ubisoft.com/en-us/news/ignt.62457': ubiTeaser(), 'https://www.ubisoft.com/en-us/news': page })(u)
  }) as FetchFn
  const src = (id: string, tag: string): SourceDef => ({ id, kind: 'ubisoftNews', url: 'https://www.ubisoft.com/en-us/news', platforms: ['ps5', 'xboxSeries', 'pc'], trust: 'official', fetch: 'auto', ps5Signal: 'always', mentions: [tag] })
  const siege = await fetchPosts(fetchFn, src('a', 'Rainbow Six Siege'))
  const wildlands = await fetchPosts(fetchFn, src('b', 'GHOST RECON WILDLANDS'))
  const division = await fetchPosts(fetchFn, src('c', "TOM CLANCY'S THE DIVISION 2"))
  assert.deepEqual(siege.map((p) => p.postId), ['ignt.62457'])
  assert.deepEqual(wildlands.map((p) => p.postId), ['ignt.62412'])
  assert.equal(division.length, 0)
  assert.equal(reads, 1, 'the shared page is read once')
})

test('Ubisoft shared news page: an article tagged with the wrong game is left to the game its title names', async () => {
  // Real case, 3 Dec: "Riders Republic Winter Season 21" was tagged RAINBOW SIX SIEGE. Here Last Rites is tagged Siege, while
  // the page tags another article GHOST RECON WILDLANDS.
  let n = 0
  const page = ubiFx('ubisoft-wildlands-game.html').replace(/GHOST RECON WILDLANDS/g, (m) => (++n === 2 ? 'RAINBOW SIX SIEGE' : m))
  const fetchFn = fakeFetch({ 'https://www.ubisoft.com/en-us/news/ignt.62412': ubiFx('ubisoft-wildlands-last-rites.html'), 'https://www.ubisoft.com/en-us/news/ignt.62457': ubiTeaser(), 'https://www.ubisoft.com/en-us/news': page })
  const posts = await fetchPosts(fetchFn, { id: 'r6', kind: 'ubisoftNews', url: 'https://www.ubisoft.com/en-us/news', platforms: ['ps5', 'xboxSeries', 'pc'], trust: 'official', fetch: 'auto', ps5Signal: 'always', mentions: ['RAINBOW SIX SIEGE'] })
  assert.deepEqual(posts.map((p) => p.postId), [])
})

test('Ubisoft news: an article page that fails to load is left for the next run, not filed as news', async () => {
  const s: SourceDef = { id: 'w', kind: 'ubisoftNews', url: 'https://www.ubisoft.com/en-us/games/tom-clancys-ghost-recon-wildlands', platforms: ['ps5', 'xboxSeries', 'pc'], trust: 'official', fetch: 'auto', ps5Signal: 'always' }
  const posts = await fetchPosts(fakeFetch({ ...ubiRoutes(), 'https://www.ubisoft.com/en-us/news/ignt.62412': { status: 503 } }), s)
  assert.deepEqual(posts.map((p) => p.postId), ['ignt.62457'])
})

test('Wildlands: the Last Rites article makes a live PS5 update with its notes (stale since 2019 before), never a PC size or version', async () => {
  const db = openDb(':memory:')
  const deps = { db, fetchFn: fakeFetch(ubiRoutes()), igdb: null }
  await seedGames(deps)
  await runIngest(deps, { force: true, games: ['ghost-recon-wildlands'] })
  const rel = db.prepare("SELECT id FROM releases WHERE game_id = 'ghost-recon-wildlands' AND announced_at = '2026-08-06T16:42:00.000Z'").get() as { id: string } | undefined
  assert.ok(rel, 'Last Rites is a release')
  const r = store.getRelease(db, rel.id)!
  const ps5 = r.platforms.find((p) => p.platform === 'ps5')!
  assert.equal(ps5.status, 'live')
  assert.equal(ps5.version, null)
  assert.equal(ps5.sizeBytes, null)
  assert.ok(r.notes.flatMap((n) => n.items).length >= 50, 'the patch notes are the notes')
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM releases WHERE game_id = 'ghost-recon-wildlands' AND announced_at LIKE '2026-08-09%'").get()!.n, 0, 'the Predator teaser is not a release')
})

test('a PS5 size comes only from the PS5 line of a post that lists several platforms', () => {
  assert.equal(ps5SizeOf('Patch size\nNintendo Switch: 897 MB\nPlayStation®5: 2.28 GB\nPlayStation®4: 4.40 GB\nPC: 2.36GB'), 2.28e9)
  assert.equal(ps5SizeOf('## Patch Sizes\n- Ubisoft Connect: 12.27 GB\n- Steam: 7.8 GB'), null)
  assert.equal(ps5SizeOf('Xbox Series X|S: 10.53 GB'), null)
  assert.equal(ps5SizeOf('The patch is 3.5 GB.'), 3.5e9)
  assert.equal(ps5SizeOf('PS5 download size is 4.2 GB'), 4.2e9)
})

test('Ubisoft news: a Twitch Drops post filed as patch notes and a season recap named "Update" are headlines; PTS notes are a test build', async () => {
  const item = (newsId: string, title: string, newsType: string, publicationDate: string) => ({ newsId, title, newsType, publicationDate, tags: [{ name: 'X' }], summary: title })
  const listing = `<script>self.__next_f.push([1,${JSON.stringify(`5:${JSON.stringify([item('ignt.1', 'The Division 2: Echoes of Central Park Launch Twitch Drops', 'patch_notes', '2026-11-03T00:00:00'), item('ignt.2', 'Operation Split Fire Mid-Season Update', 'Season update', '2026-10-16T00:00:00'), item('ignt.3', 'Y11S3.3 Patch Notes', 'patch_notes', '2026-11-03T10:00:00')])}\n`)}])</script>`
  const article = (md: string) => `<script>self.__next_f.push([1,${JSON.stringify(`9:T${Buffer.byteLength(md).toString(16)},${md}\n`)}])</script>`
  const s: SourceDef = { id: 'x', kind: 'ubisoftNews', url: 'https://www.ubisoft.com/en-us/news', platforms: ['ps5', 'xboxSeries', 'pc'], trust: 'official', fetch: 'auto', ps5Signal: 'always' }
  const posts = await fetchPosts(
    fakeFetch({
      'https://www.ubisoft.com/en-us/news/ignt.1': article('Tune in from November 3.\n\n## How to earn your rewards\n- Link your accounts'),
      'https://www.ubisoft.com/en-us/news/ignt.2': article('The season is well underway.\n\n## Legend Division\n- The all-new Legend Division is officially live'),
      'https://www.ubisoft.com/en-us/news/ignt.3': article('## Refinement changes\n- Reduced recoil'),
      'https://www.ubisoft.com/en-us/news': listing,
    }),
    s,
  )
  assert.deepEqual(posts.map((p) => [p.postId, !!p.news]), [['ignt.3', false], ['ignt.1', true], ['ignt.2', true]])
  assert.ok(isTestBuildPost('Spearfall PTS Patch Notes'))
})

// bug-100: Jun's Takashi session listed trailers, anti-cheat notices, dev blogs and plans as updates for the live-service games.
test('trailers, teasers and studio news are never updates, even tagged patchnotes; real patch titles that use the same words stay', async () => {
  const { isNewsOnlyTitle } = await import('../src/ingest/claims.ts')
  for (const t of ['Destiny 2: Ash & Iron Major Update Trailer', '"Spectre 35" Update Trailer!', 'Tower of Power | Free Update Trailer', 'Competitive Integrity Update: Modified PlayStation 4 Consoles',
    'An Update from the Anti-Cheat Team - 11/19/2026', 'Dev Blog | Custom Servers: December Update Preview', 'Update Preview & Server Maintenance on Nov 26',
    '[Important Notice] Details on Client Update & Launcher Replacement on Steam', 'December patch plans and last livestream of the year', 'Sifu | Final Title Update Reveal Teaser'])
    assert.equal(isNewsOnlyTitle(t, { patchnotesTag: true }), true, t)
  for (const t of ['Apex Legends: Latest Update 11/25/2026', 'Update 17.0.1', 'Patch Notes 1.4 - Character Reveal', 'Update 2.3 is out now! Watch the trailer', 'Hotfix 1.0.4 (trailer crash fixed)',
    'Destiny 2: Monument of Triumph Update', 'October 29: Patch Notes', 'Patch 1.3: Anti-Cheat improvements'])
    assert.equal(isNewsOnlyTitle(t, { patchnotesTag: true }), false, t)
})

// bug-099: Terry's Cyberpunk 2.5 page showed the REDstreams announcement, three times over. The studio's patch notes were in an earlier post headed
// "Check out what's coming ...", tagged patchnotes; the release is the "out now" post. Fixture is trimmed from the live Steam news.
test('Cyberpunk 2.5: the release is the "out now" post but its notes are the earlier patchnotes-tagged post; stream, credit and intro lines are not notes', async () => {
  const items = JSON.parse(readFileSync(new URL('./fixtures/cyberpunk-2-5-steam-posts.json', import.meta.url), 'utf8'))
  const db = openDb(':memory:')
  const deps = { db, fetchFn: fakeFetch({ 'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=1091500': steamNews(items) }), igdb: null }
  await seedGames(deps)
  await runIngest(deps, { force: true, games: ['cyberpunk-2077'], named: true })
  const rel = store.getRelease(db, 'cyberpunk-2077@2.5')!
  assert.equal(rel.announcedAt, '2026-10-22T10:06:54.000Z')
  const titles = rel.notes.map((sec) => sec.title)
  assert.ok(titles.includes('Edgerunners Content') && titles.includes('Technology') && titles.includes('Fixes'), titles.join(', '))
  const all = rel.notes.flatMap((sec) => sec.items.map((i) => i.text))
  for (const bad of [/REDstreams/i, /Join us/i, /Tune in/i, /thank you to/i, /read through the list/i, /Patch notes for Cyberpunk/i]) assert.ok(!all.some((t) => bad.test(t)), String(bad))
  assert.equal(new Set(all.map((t) => t.toLowerCase())).size, all.length, 'a line appears once')
})

test('stream, live-event and credit lines are promo; real change lines that mention the same words are kept', async () => {
  const { isPromoLine } = await import('../src/ingest/notes.ts')
  for (const t of [
    "Join us this Wednesday, October 21st at 5 PM CEST for a closer look at Edgerunners 2 Update (2.5) and some of its new features. We're talking cyberware customization.",
    'Tune in on Twitch, YouTube or Steam:',
    'A huge thank you to Taisei Uchida (Original Art), Yukiko Kakita (Ink & Paint Check), and Yuichiro Tozawa (Special Effects) for their contributions to the official illustration.',
    'Chrome up, chooms! Watch live on Twitch at 5 PM CEST.',
    "Patch notes for Cyberpunk 2077's Edgerunners 2 Update (2.5) are now available for your early perusal.",
  ]) assert.equal(isPromoLine(t), true, t)
  for (const t of ['Fixed an issue where the live stream audio cut out in Photo Mode', 'Added a tune in option to the radio', 'Fixed the Twitch Drops reward not appearing'])
    assert.equal(isPromoLine(t), false, t)
})

test('diamond-marker items are split, one note item each (Stellar Blade 1.2.0, Ezra 7 Dec 2026)', () => {
  // Shape of Stellar Blade 1.2.0: each change is a 🔸 line under a heading line that ends in a colon, after a list item.
  const body = '[list][*]Badges, Trading Cards, Still and Animated Backgrounds, Stickers, and more![/list]\n🔸As a token of appreciation, we\'ve prepared 7 newly arranged tracks.\nDon’t Forget Me (Refresh)\n🔸"Hard Mode" is now available from the start of the game.\n🔸If saving fails during gameplay, a save failure message will be displayed.'
  const items = extractNotes(body).flatMap((s) => s.items.map((i) => i.text))
  // The plain line under it (a track name) still describes that item, as under any list item.
  assert.ok(items.includes('🔸As a token of appreciation, we\'ve prepared 7 newly arranged tracks.: Don’t Forget Me (Refresh)'), items.join(' | '))
  assert.ok(items.includes('🔸"Hard Mode" is now available from the start of the game.'), items.join(' | '))
  assert.ok(items.includes('🔸If saving fails during gameplay, a save failure message will be displayed.'), items.join(' | '))
  // Several on one line (Knock on the Coffin Lid): one item each.
  const run = extractNotes('🔸 There is no final battle yet 🔸 Not all monsters in the glossary are displayed').flatMap((s) => s.items.map((i) => i.text))
  assert.deepEqual(run, ['🔸 There is no final battle yet', '🔸 Not all monsters in the glossary are displayed'])
})

test('kineticNews reads Kinetic Games\' index and a patch-notes article (Phasmophobia)', () => {
  const index = `<a href="/news/phasmophobia-v02000-resonance-patch-notes" class="post-preview" style="x"><div class="game"></div><time datetime="2026-11-24T11:44:32.374Z" class="published-date">11/24/2026</time><div class="post-title" data-v-1>Phasmophobia v0.20.0.0 - Resonance Patch Notes</div></a>
<a href="/news/edgefield-rework" class="post-preview"><time datetime="2026-12-01T12:00:00.000Z">12/1/2026</time><div class="post-title">Announcing - Edgefield Rework</div></a>
<a href="/news/cursedhollow-hotfix" class="post-preview"><time datetime="2026-10-02T09:00:00.000Z">x</time><div class="post-title">Phasmophobia Cursed Hollow - Hotfix v0.12.1.1</div></a>
<a href="/news/other-game-patch-notes" class="post-preview"><time datetime="2026-10-03T09:00:00.000Z">x</time><div class="post-title">Another Kinetic Game v1.2 - Patch Notes</div></a>`
  const items = kineticIndex(index, 'https://kineticgames.co.uk/news', ['Phasmophobia'])
  assert.deepEqual(items.map((i) => i.url), ['https://kineticgames.co.uk/news/phasmophobia-v02000-resonance-patch-notes', 'https://kineticgames.co.uk/news/cursedhollow-hotfix'])
  assert.equal(items[0]!.publishedAt, '2026-11-24T11:44:32.374Z')
  // Another Kinetic game's patch notes are dropped when the source names the game; with no names they pass.
  assert.equal(kineticIndex(index, 'https://kineticgames.co.uk/news').length, 3)
  const article = `<main><section><div class="richTextContainer post-rich-text" style=""><div class="payload-richtext"><p>Welcome back.</p><h3>Console Specific Fixes</h3><ul><li>Fixed an issue where PS5 players were not kicked.</li></ul></div></div></section></main><footer>Privacy</footer>`
  const body = kineticArticle(article)
  assert.match(body, /Console Specific Fixes\nFixed an issue where PS5 players/)
  assert.doesNotMatch(body, /Privacy/)
  assert.equal(kineticArticle('<main>nothing</main>'), '')
})

test('Bungie news (Destiny 2): the public RSS gives numbered updates with absolute links and no body; updates of other Bungie games and community posts are left out', async () => {
  const rss = `<?xml version="1.0"?><rss version="2.0"><channel>
<item><title>Destiny 2 Update 9.7.0.6</title><link>/7/en/News/Article/destiny_2_update_9_7_0_6</link><pubDate>Tue, 20 Oct 2026 17:00:00 GMT</pubDate><guid isPermaLink="false">blt46ddf</guid><description>The one with just an Eververse fix</description></item>
<item><title>Marathon Update 1.1.9.7</title><link>/7/en/News/Article/marathon_update_1_1_9_7</link><pubDate>Tue, 10 Nov 2026 17:00:00 GMT</pubDate><guid isPermaLink="false">blt1</guid><description>Marathon</description></item>
<item><title>Bungie Community Update – October 2026</title><link>/7/en/News/Article/bungiecommunityupdate_10_27</link><pubDate>Thu, 29 Oct 2026 16:00:00 GMT</pubDate><guid isPermaLink="false">blt2</guid><description>Destiny 2 and Marathon</description></item>
</channel></rss>`
  const s: SourceDef = { id: 'destiny-2-bungie-news', kind: 'rss', url: 'https://www.bungie.net/en/rss/News', platforms: ['ps5', 'xboxSeries', 'pc'], trust: 'official', fetch: 'auto', ps5Signal: 'always', mentions: ['Destiny 2'], patchOnly: true, titleMatch: 'Update \\d', alwaysPending: true, titleOnly: true }
  const fetchFn = (async () => new Response(rss, { status: 200, headers: { 'content-type': 'application/rss+xml' } })) as unknown as FetchFn
  const posts = await fetchPosts(fetchFn, s)
  assert.deepEqual(posts.map((p) => [p.title, p.url, p.body, !!p.news]), [
    ['Destiny 2 Update 9.7.0.6', 'https://www.bungie.net/7/en/News/Article/destiny_2_update_9_7_0_6', '', false],
  ])
})

test('a "FIX 1.55" title and "we have just released a small update" are patch posts; "fix" alone and a sale are not (Dying Light, 19 Mar 2026)', () => {
  assert.equal(looksLikePatch('DYING LIGHT FIX 1.55'), true)
  assert.equal(looksLikePatch('Hotfix 2.1.3 is live'), true)
  assert.equal(looksLikePatch('Quick fix for the bundle'), false)
  assert.equal(looksLikePatch('Dying Light anniversary sale'), false)
  assert.equal(bodyAnnouncesPatch('Survivors! We have just released a small update for Dying Light, which addresses an issue that occurred when loading saves. Download the latest version - 1.55.'), true)
  assert.equal(bodyAnnouncesPatch('We have just released a trailer for the next season.'), false)
  // Palworld, 4 Dec 2026: an announcement trailer for an update coming on 15 Dec is not a patch.
  assert.equal(bodyAnnouncesPatch("Palworld's upcoming v1.1 update is coming on December 15! We've released a new update announcement trailer featuring Zoe."), false)
  assert.equal(bodyAnnouncesPatch('We have just released a small update announcement trailer.'), false)
})

test('zendeskHelp: a studio help center section becomes posts, newest first, drafts skipped', async () => {
  const { parseZendeskArticles, zendeskTarget } = await import('../src/ingest/adapters.ts')
  assert.equal(zendeskTarget('https://support.sms.playstation.com/hc/en-us/sections/10344846669325-Patch-Notes').api, 'https://support.sms.playstation.com/api/v2/help_center/en-us/sections/10344846669325/articles.json?per_page=100&sort_by=created_at&sort_order=desc')
  assert.equal(zendeskTarget('https://support.insomniac.games/hc/en-us/categories/46479267149715-Marvel-s-Spider-Man-2').api.includes('/categories/46479267149715/articles.json'), true)
  assert.throws(() => zendeskTarget('https://support.sms.playstation.com/hc/en-us/articles/1-x'))
  const posts = parseZendeskArticles('sms-help', [
    { id: 42678578786829, title: 'Patch Notes [v. 06.06]', html_url: 'https://support.sms.playstation.com/hc/en-us/articles/42678578786829', created_at: '2026-01-14T10:00:00Z', body: '<p><em>[Game Version 06.06]</em></p><h2>Updates</h2><ul><li>Adds compatibility for Power Saver mode on PS5</li></ul>' },
    { id: 2, title: 'Draft', html_url: 'x', created_at: '2026-01-15T10:00:00Z', body: '<p>x</p>', draft: true },
    { id: 3, title: 'Empty', html_url: 'y', created_at: '2026-01-16T10:00:00Z', body: '' },
  ])
  assert.deepEqual(posts.map((p) => [p.postId, p.title, p.publishedAt]), [['42678578786829', 'Patch Notes [v. 06.06]', '2026-01-14T10:00:00.000Z']])
  assert.match(posts[0]!.body, /Power Saver/)
  // A title that names its own release day wins over the day the article was written.
  assert.equal(parseZendeskArticles('b', [{ id: 9, title: 'Patch 1.036.178 (July 21, 2025)', html_url: 'z', created_at: '2025-07-18T09:00:00Z', body: '<p>x</p>' }])[0]!.publishedAt, '2025-07-21T12:00:00.000Z')
  // A title that names a day still ahead is not a patch that is out: skipped until that day arrives.
  const week = (d: number) => new Date(Date.now() + d * 86400_000).toLocaleDateString('en-US', { month: 'long', day: 'numeric', year: 'numeric', timeZone: 'UTC' })
  const future = { id: 10, title: `Patch 1.040 (${week(7)})`, html_url: 'f', created_at: new Date().toISOString(), body: '<p>x</p>' }
  const past = { id: 11, title: `Patch 1.039 (${week(-7)})`, html_url: 'p', created_at: new Date(Date.now() - 12 * 86400_000).toISOString(), body: '<p>x</p>' }
  assert.deepEqual(parseZendeskArticles('b', [future, past]).map((p) => p.postId), ['11'])
  assert.equal(Date.parse(parseZendeskArticles('b', [past])[0]!.publishedAt) > Date.now() - 8 * 86400_000, true, 'the title day wins over created_at')
})

test('zendeskHelp: an article that names PC, Steam or Windows in its title and not PS5 is not read as a PS5 patch', async () => {
  const { parseZendeskArticles } = await import('../src/ingest/adapters.ts')
  const a = (id: number, title: string) => ({ id, title, html_url: `u${id}`, created_at: '2025-03-01T10:00:00Z', body: '<p>Fixed a crash.</p>' })
  // Titles as the three sections publish them (saved fixtures above): kept.
  const kept = parseZendeskArticles('b', [a(1, 'Patch Notes [v. 06.06]'), a(2, 'Release notes v1.006.000 - QSSR Update'), a(3, 'The Last of Us Part II Remastered PS5 Patch 2.1.1')])
  assert.equal(kept.length, 3)
  // Invented PC titles (the saved sections hold none): dropped; naming PS5 as well keeps it.
  const dropped = parseZendeskArticles('b', [a(4, 'PC Patch Notes [v. 1.2]'), a(5, 'Steam Release notes v1.4.0'), a(6, 'Patch 2.1.0 for Windows'), a(7, 'Patch 2.1.0 (PS5 and PC)')])
  assert.deepEqual(dropped.map((p) => p.postId), ['7'])
})

test('bug-169: a notesGap game keeps its sources (the versions are known) and says why and what next', () => {
  const gapped = Object.entries(registry.games).filter(([, g]) => g.notesGap)
  assert.ok(gapped.length >= 6, 'the Fortnite, Sony first-party and Rockstar games are written down')
  for (const [id, g] of gapped) {
    assert.ok(g.sources.length > 0 && !g.sourceGap, `${id}: a game with no source at all is patchSource false, not notesGap`)
    for (const k of ['reason', 'next', 'since'] as const) assert.ok(g.notesGap![k]?.length > 3, `${id}.notesGap.${k}`)
  }
  assert.ok(registry.games.fortnite!.notesGap, 'Fortnite (bug-132)')
})
