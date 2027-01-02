import assert from 'node:assert/strict'
import { test } from 'node:test'
import { confirmPlatform } from '../src/confirm.ts'
import { openDb } from '../src/db.ts'
import { runIngest, seedGames, ps4SinceFromIndex } from '../src/ingest/pipeline.ts'
import { ps5CoveredLine } from '../src/ingest/classify.ts'
import { pcTitledPost } from '../src/ingest/claims.ts'
import type { DatabaseSync } from 'node:sqlite'
import { alertCopy, headlineOf, MAX_ALERT_BODY, notesAddedCopy, pushPs5Release, pushNewPs5, updateLabel } from '../src/push/notify.ts'

const gameName = (db: DatabaseSync, id: string) =>
  (db.prepare('SELECT name FROM games WHERE id = ?').get(id) as { name: string }).name
import type { Apns } from '../src/push/apns.ts'
import * as store from '../src/store.ts'
import { getRelease, newsOf, promoteAnnounced } from '../src/store.ts'
import { clearRobotsCache } from '../src/http.ts'
import { hotGameIds, HOT_MAX } from '../src/hot.ts'
import { fakeFetch, pressArticle, pressIndexPage, rss, steamNews } from './helpers.ts'

const recent = (h: number) => new Date(Date.now() - h * 3600_000).toISOString()

const setup = async (beforeIngest?: (db: ReturnType<typeof openDb>) => void) => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260': steamNews([
      { gid: '1', title: 'The Blood of Dawnwalker - Update 1.1', date: recent(30), contents: 'Update 1.1 is out now on PC! Notes for PlayStation 5 follow on our site.[h2]Highlights[/h2][list][*]Added photo mode[*]Fixed a crash[/list]', tags: ['patchnotes'] },
      { gid: '2', title: 'Community Update: art contest', date: recent(20), contents: 'Not a patch' },
      { gid: '3', title: 'Hotfix 1.0.5', date: recent(40), contents: 'Hotfix 1.0.5 is now live on PC, PS5 and Xbox Series X|S. It fixes a crash when using a PS5 controller on PC.', tags: ['patchnotes'] },
      { gid: '4', title: 'Patch 1.2', date: recent(3), contents: 'Patch 1.2 is live on PC. Console versions will follow after certification.', tags: ['patchnotes'] },
      { gid: '5', title: 'Hotfix 1.1.1', date: recent(5), contents: 'Small fixes. [url=https://store.steampowered.com/app/3751260]PS5 wishlist[/url] [url="https://dawnwalkergame.com/news/hotfix-1-1-1"]Read the PlayStation notes[/url]', tags: ['patchnotes'] },
    ]),
    'https://www.pushsquare.com/news/dw-1-1': pressArticle('Dawnwalker PS5 Patch 1.1 Out Now, 13GB Update', 'The patch is 12.882GB on PS5 and brings it to version 01.004.000.'),
    'https://www.pushsquare.com/news/kcd2-1-7': pressArticle('Kingdom Come Deliverance 2 Patch 1.7 Coming Next Week on PS5', 'Warhorse says patch 1.7 is in certification.'),
    'https://www.pushsquare.com/tags/updates': pressIndexPage([
      { title: 'Dawnwalker PS5 Patch 1.1 Out Now, 13GB Update', path: 'news/dw-1-1', date: recent(10), tags: ['Bandai Namco', 'PS5', 'Dawnwalker', 'Updates'] },
      { title: 'Kingdom Come Deliverance 2 Patch 1.7 Coming Next Week on PS5', path: 'news/kcd2-1-7', date: recent(9) },
      { title: 'Unrelated game gets Patch 2.0', path: 'news/other', date: recent(9) },
      { title: 'Minecraft Dungeons Update 1.2 is out now', path: 'news/mcd', date: recent(8) },
      { title: 'Huge 30GB Update Prepares Ghost of Yotei for DLC', path: 'news/yotei', date: recent(7) },
      { title: 'Elden Ring: All Patch 1.05 Notes', path: 'guides/elden-ring-patches', date: recent(6) },
    ]),
    'https://blog.playstation.com/feed/': rss([
      { title: 'Kingdom Come: Deliverance II Update 1.6 arrives on PS5 today', link: 'https://blog.playstation.com/kcd2-1-6', date: recent(2), body: '<h2>New</h2><ul><li>Added a new quest line</li></ul>' },
    ]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  beforeIngest?.(db)
  return { db, deps, summary: await runIngest(deps) }
}

test('a Steam patch is taken as out on PS5 too, unless it says consoles get it later; it keeps its links', async () => {
  const { db } = await setup()
  const hotfix = getRelease(db, 'dawnwalker@1.1.1')!
  const ps5 = hotfix.platforms.find((p) => p.platform === 'ps5')!
  assert.deepEqual([ps5.status, ps5.verification, ps5.liveAt?.verification, ps5.version, ps5.alert?.style], ['live', 'assumed', 'assumed', null, 'standard'])
  assert.deepEqual(hotfix.links, { steamNotes: 'https://store.steampowered.com/news/app/3751260/view/5', ps5Page: 'https://dawnwalkergame.com/news/hotfix-1-1-1' })
  const later = getRelease(db, 'dawnwalker@1.2')!
  assert.deepEqual(later.platforms.find((p) => p.platform === 'ps5')!.status, 'announced')
  assert.equal(later.platforms.find((p) => p.platform === 'ps5')!.alert, undefined)
  assert.deepEqual(later.links, { steamNotes: 'https://store.steampowered.com/news/app/3751260/view/4' })
  // A week after Steam, a console-later update counts as live on PS5, dated from Steam, without an alert once stale.
  assert.equal(promoteAnnounced(db, new Date(Date.now() + 6 * 86400e3)), 0)
  assert.equal(promoteAnnounced(db, new Date(Date.now() + 8 * 86400e3)), 1)
  const promoted = getRelease(db, 'dawnwalker@1.2')!.platforms.find((p) => p.platform === 'ps5')!
  assert.deepEqual([promoted.status, promoted.verification, promoted.liveAt?.value], ['live', 'assumed', getRelease(db, 'dawnwalker@1.2')!.platforms.find((p) => p.platform === 'pc')!.liveAt?.value])
  // Roadmap 11: it earns its one alert now, counted from the moment it went live, not Steam's week-old date.
  const row = db.prepare("SELECT pushed_at, alert_from FROM platform_releases WHERE release_id = 'dawnwalker@1.2' AND platform = 'ps5'").get()!
  assert.equal(row.pushed_at, null)
  assert.ok(row.alert_from)
  assert.equal(promoted.alert?.style, 'standard')
  assert.equal(promoted.alert?.from, row.alert_from)
  assert.equal(promoteAnnounced(db, new Date(Date.now() + 9 * 86400e3)), 0)
  const sent: unknown[] = []
  const apns = { send: async (_t: string, _e: string, payload: object) => (sent.push(payload), { status: 200 }) } as unknown as Apns
  const t = new Date().toISOString()
  db.prepare("INSERT INTO devices (id, key_hash, apns_token, environment, created_at, updated_at) VALUES ('c', 'hc', ?, 'production', ?, ?)").run('c'.repeat(64), t, t)
  db.prepare("INSERT INTO follows (device_id, game_id, notify) VALUES ('c', 'dawnwalker', 'all')").run()
  // The push job runs against the real clock, so the promotion time must be fresh for it; here it was set 8 days ahead.
  db.prepare("UPDATE platform_releases SET alert_from = ? WHERE release_id = 'dawnwalker@1.2' AND platform = 'ps5'").run(t)
  assert.equal((await pushPs5Release(db, apns, 'dawnwalker@1.2', { maxAgeHours: 72 })).sent, 1)
  assert.equal((await pushPs5Release(db, apns, 'dawnwalker@1.2', { maxAgeHours: 72 })).skipped, 'alreadyPushed')
  assert.equal(sent.length, 1)
  // s-notes-build-seen-alert: the payload says whether notes are still to come, so the app can pair it with notes-arrived.
  const p0 = sent[0] as { aps: { alert: { body: string } }; notesPending?: boolean }
  const hasNotes = getRelease(db, 'dawnwalker@1.2')!.notes.some((s) => s.items.length > 0)
  assert.equal(p0.notesPending, hasNotes ? undefined : true)
  db.prepare("UPDATE releases SET notes = '[]' WHERE id = 'dawnwalker@1.1.1'").run()
  db.prepare("UPDATE platform_releases SET pushed_at = NULL, alert_from = ? WHERE release_id = 'dawnwalker@1.1.1' AND platform = 'ps5'").run(t)
  assert.equal((await pushPs5Release(db, apns, 'dawnwalker@1.1.1', { maxAgeHours: 72 })).sent, 1)
  const bare = sent[1] as { aps: { alert: { title: string; body: string } }; notesPending?: boolean }
  assert.deepEqual([bare.aps.alert.title, bare.aps.alert.body, bare.notesPending],
    // A Steam patch is assumed on PS5, so its alert says so (copy-alert-steam-only-likely-on-ps5); notes still pending.
    ['New update', `${updateLabel(gameName(db, 'dawnwalker'), getRelease(db, 'dawnwalker@1.1.1')!.displayName)} is out on PC and likely on PS5.`, true])
  // Quinn's edge: notes that are all PC-only are not PS5 notes, so that alert also waits for notes (notesPending); being a Steam
  // patch, its words are the likely-on-PS5 ones.
  db.prepare("UPDATE releases SET notes = ? WHERE id = 'dawnwalker@1.1.1'").run(JSON.stringify([{ title: 'PC', items: [{ text: 'Fixed a DLSS crash on PC', category: 'fixed', pcOnly: true, ps5ProOnly: false }] }]))
  db.prepare("UPDATE platform_releases SET pushed_at = NULL WHERE release_id = 'dawnwalker@1.1.1' AND platform = 'ps5'").run()
  await pushPs5Release(db, apns, 'dawnwalker@1.1.1', { maxAgeHours: 72 })
  const pcOnly = sent[2] as { aps: { alert: { body: string } }; notesPending?: boolean }
  assert.deepEqual([pcOnly.aps.alert.body.endsWith(' is out on PC and likely on PS5.'), pcOnly.notesPending], [true, true])
  // A studio post that names PS5 is that update's PS5 page.
  assert.equal(getRelease(db, 'kcd2@1.6')!.links.ps5Page, 'https://blog.playstation.com/kcd2-1-6')
})

test('Steam sets PC as official; a PS5 mention also goes to review', async () => {
  const { db, summary } = await setup()
  const r = getRelease(db, 'dawnwalker@1.1')!
  assert.equal(r.kind, 'major')
  assert.equal(r.kindBasis, 'studio')
  const pc = r.platforms.find((p) => p.platform === 'pc')!
  assert.equal(pc.verification, 'official')
  assert.ok(!summary.created.some((id) => id.includes('community')))
  const review = db.prepare("SELECT reason FROM review_items WHERE release_id = 'dawnwalker@1.1' ORDER BY reason").all().map((x: any) => x.reason)
  assert.ok(review.includes('steamMentionsPs5'))
})

test('a studio post that says the update is live on PS5 makes the PS5 row official, with no person', async () => {
  const { db } = await setup()
  const ps5 = getRelease(db, 'dawnwalker@1.0.5')!.platforms.find((p) => p.platform === 'ps5')!
  assert.deepEqual([ps5.status, ps5.verification, ps5.liveAt?.verification, ps5.alert?.style], ['live', 'official', 'official', 'standard'])
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM review_items WHERE release_id = 'dawnwalker@1.0.5' AND resolved_at IS NULL").get()!.n, 0)
})

test('press fills PS5 facts as reported, matched by name and version', async () => {
  const { db } = await setup()
  const ps5 = getRelease(db, 'dawnwalker@1.1')!.platforms.find((p) => p.platform === 'ps5')!
  assert.equal(ps5.status, 'live')
  assert.equal(ps5.verification, 'reported')
  assert.equal(ps5.version?.value, '01.004.000')
  assert.equal(ps5.version?.verification, 'reported')
  assert.equal(ps5.sizeBytes?.value, 12.882e9)
  // A headline about next week's patch is announced, not live, and has no live date.
  const next = getRelease(db, 'kcd2@1.7')!.platforms.find((p) => p.platform === 'ps5')!
  assert.equal(next.status, 'announced')
  assert.equal(next.liveAt, null)
  // A headline without a version is not a release name.
  const yotei = db.prepare("SELECT display_name, kind FROM releases WHERE game_id = 'yotei'").all() as { display_name: string; kind: string }[]
  assert.deepEqual(yotei.map((r) => [r.display_name, r.kind]), [['PS5 update', 'silent']])
  // "Minecraft Dungeons" is not Minecraft, a guide is not news, and an unknown game is not tracked.
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM releases WHERE game_id NOT IN ('dawnwalker','kcd2','yotei')").get()!.n, 0)
})

test('an official PS5 post is pending until a person confirms; push fires once', async () => {
  const { db } = await setup()
  const id = 'kcd2@1.6'
  assert.equal(getRelease(db, id)!.platforms.find((p) => p.platform === 'ps5')!.verification, 'pending')
  assert.ok(db.prepare("SELECT 1 FROM review_items WHERE release_id = ? AND reason = 'officialPost'").get(id))

  // Two followers: one wants everything, one only major updates, one opted out.
  const t = new Date().toISOString()
  for (const [dev, notify] of [['a', 'all'], ['b', 'major'], ['c', 'off']] as const) {
    db.prepare("INSERT INTO devices (id, key_hash, apns_token, environment, created_at, updated_at) VALUES (?, ?, ?, 'production', ?, ?)").run(dev, `h${dev}`, dev.repeat(64), t, t)
    db.prepare('INSERT INTO follows (device_id, game_id, notify) VALUES (?, ?, ?)').run(dev, 'kcd2', notify)
  }
  const sent: { token: string; payload: any }[] = []
  const apns = { send: async (token: string, _env: string, payload: object) => (sent.push({ token, payload }), { status: 200 }) } as unknown as Apns

  confirmPlatform(db, id, 'ps5', { sourceId: 'playstation-blog', version: '01.006.000' })
  const ps5 = getRelease(db, id)!.platforms.find((p) => p.platform === 'ps5')!
  assert.equal(ps5.verification, 'official')
  assert.equal(ps5.status, 'live')
  assert.equal(ps5.version?.verification, 'official')

  const first = await pushPs5Release(db, apns, id, { maxAgeHours: 72 })
  assert.equal(first.sent, 2)
  assert.deepEqual(sent.map((s) => s.token).sort(), ['a'.repeat(64), 'b'.repeat(64)])
  assert.equal(sent[0]!.payload.releaseId, id)
  assert.deepEqual(sent[0]!.payload.aps.alert, { title: 'New PS5 update', body: `${gameName(db, sent[0]!.payload.gameId)} has a new PS5 update.` })
  assert.equal(sent[0]!.payload.aps['interruption-level'], 'active')
  assert.equal(getRelease(db, id)!.platforms.find((p) => p.platform === 'ps5')!.alert?.style, 'standard')
  assert.equal((await pushPs5Release(db, apns, id, { maxAgeHours: 72 })).skipped, 'alreadyPushed')
  assert.equal(db.prepare('SELECT COUNT(*) AS n FROM review_items WHERE release_id = ? AND resolved_at IS NULL').get(id)!.n, 0)
})

test('every update live on PS5 earns one standard alert; a press-only report earns none; confirming does not alert again', async () => {
  const { db } = await setup()
  const id = 'dawnwalker@1.1'
  const t = new Date().toISOString()
  db.prepare("INSERT INTO devices (id, key_hash, apns_token, environment, created_at, updated_at) VALUES ('a', 'ha', ?, 'production', ?, ?)").run('a'.repeat(64), t, t)
  db.prepare("INSERT INTO follows (device_id, game_id, notify) VALUES ('a', 'dawnwalker', 'all')").run()
  const sent: any[] = []
  const apns = { send: async (_t: string, _e: string, payload: object) => (sent.push(payload), { status: 200 }) } as unknown as Apns
  assert.equal(getRelease(db, id)!.platforms.find((p) => p.platform === 'ps5')!.alert?.style, 'standard')

  const out = await pushNewPs5(db, apns, { maxAgeHours: 1e6 })
  // Yōtei is press-only (no Steam post, no studio post): no alert, no tag, and its push is not claimed.
  assert.equal(out.filter((o) => o.releaseId.startsWith('yotei@')).length, 0)
  assert.equal(getRelease(db, (db.prepare("SELECT release_id FROM platform_releases WHERE release_id LIKE 'yotei@%' AND platform = 'ps5'").get() as { release_id: string }).release_id)!.platforms.find((p) => p.platform === 'ps5')!.alert, undefined)
  assert.ok(out.filter((o) => !o.releaseId.startsWith('yotei@')).every((o) => o.style === 'standard'))
  const p = sent.find((x) => x.releaseId === id)
  assert.deepEqual(p.aps.alert, { title: 'New PS5 update', body: `${gameName(db, p.gameId)} has a new PS5 update.` })
  assert.ok(p.digest && typeof p.digest.new === 'number', 'payload carries digest counts')
  // s-09-comeback-push-reword: the extension may reword it on the device, from the label, the UTC day and the digest counts.
  assert.equal(p.aps['mutable-content'], 1)
  assert.equal(p.label, updateLabel(gameName(db, p.gameId), getRelease(db, id)!.displayName))
  assert.equal(p.day, getRelease(db, id)!.announcedAt.slice(0, 10))
  assert.equal(p.aps['interruption-level'], 'active')
  assert.equal((await pushNewPs5(db, apns, { maxAgeHours: 1e6 })).length, 0)

  const before = sent.length
  confirmPlatform(db, id, 'ps5', { sourceId: 'dawnwalker-news', version: '01.004.001' })
  assert.equal((await pushPs5Release(db, apns, id, { maxAgeHours: 1e6 })).skipped, 'alreadyPushed')
  assert.equal(sent.length, before)
  // Announced rows earn no alert.
  assert.equal(getRelease(db, 'kcd2@1.7')!.platforms.find((p) => p.platform === 'ps5')!.alert, undefined)
})

test('press never downgrades an official fact, and a second ingest reads nothing twice', async () => {
  const { db, deps } = await setup()
  confirmPlatform(db, 'dawnwalker@1.1', 'ps5', { sourceId: 'dawnwalker-news', version: '01.004.001' })
  const again = await runIngest(deps, { force: true })
  assert.equal(again.created.length, 0)
  const ps5 = getRelease(db, 'dawnwalker@1.1')!.platforms.find((p) => p.platform === 'ps5')!
  assert.equal(ps5.version?.value, '01.004.001')
  assert.equal(ps5.verification, 'official')
})

test('sources are polled at most hourly, and a 403 switches a source off', async () => {
  const db = openDb(':memory:')
  const deps = { db, fetchFn: fakeFetch({ 'https://www.remedygames.com/news': { status: 403 } }), igdb: null }
  await seedGames(deps)
  const first = await runIngest(deps)
  assert.ok(first.errors.some((e) => e.sourceId === 'remedy-news' && /manual/.test(e.error)))
  const second = await runIngest(deps)
  assert.equal(second.polled.length, 0)
  const forced = await runIngest(deps, { force: true })
  assert.ok(!forced.polled.includes('remedy-news'))
})

test('roadmap 11: a stale report is stored as pushed with no alert; a patch dated before the PS5 launch is not live on PS5', async () => {
  const { db } = await setup()
  const t = new Date().toISOString()
  db.prepare("INSERT INTO devices (id, key_hash, apns_token, environment, created_at, updated_at) VALUES ('b', 'hb', ?, 'production', ?, ?)").run('b'.repeat(64), t, t)
  db.prepare("INSERT INTO follows (device_id, game_id, notify) VALUES ('b', 'dawnwalker', 'all')").run()
  const sent: unknown[] = []
  const apns = { send: async (_t: string, _e: string, payload: object) => (sent.push(payload), { status: 200 }) } as unknown as Apns
  const yotei = 'dawnwalker@1.1'
  db.prepare("UPDATE platform_releases SET live_at = ? WHERE release_id = ? AND platform = 'ps5'").run(JSON.stringify({ value: recent(100), verification: 'reported', sourceId: 'x' }), yotei)
  const out = await pushPs5Release(db, apns, yotei, { maxAgeHours: 72 })
  assert.equal(out.skipped, 'tooOld')
  assert.equal(sent.length, 0)
  assert.ok(db.prepare("SELECT pushed_at FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(yotei)!.pushed_at)
  assert.equal((await pushPs5Release(db, apns, yotei, { maxAgeHours: 72 })).skipped, 'alreadyPushed')
})

test('roadmap 11: a Steam patch dated before the game\'s PS5 launch is not live on PS5', async () => {
  const { db } = await setup((d) => d.prepare("UPDATE games SET ps5_release = '2099-01-01' WHERE id = 'dawnwalker'").run())
  const r = getRelease(db, 'dawnwalker@1.1.1')!
  assert.equal(r.platforms.find((p) => p.platform === 'pc')!.status, 'live')
  assert.equal(r.platforms.find((p) => p.platform === 'ps5'), undefined)
})

test('roadmap 9: checkedAt follows the latest fetch, and a PC number never reaches the PS5 row', async () => {
  const { db, deps } = await setup()
  const ps5 = () => getRelease(db, 'dawnwalker@1.1.1')!.platforms.find((p) => p.platform === 'ps5')!
  assert.equal(ps5().version, null)
  const t0 = ps5().liveAt!.checkedAt
  await new Promise((r) => setTimeout(r, 5))
  db.prepare('UPDATE source_state SET last_fetched_at = NULL').run()
  db.prepare('DELETE FROM seen_posts').run()
  await runIngest(deps)
  assert.ok(ps5().liveAt!.checkedAt > t0)
  assert.equal(ps5().version, null)
})

test('roadmap 11: the hot set is the games with a patch in the last 14 days plus the pinned list; a hot run skips the rest', async () => {
  const { db, deps } = await setup()
  const hot = hotGameIds(db, new Date(), ['yotei'])
  assert.ok(hot.has('yotei') && hot.has('dawnwalker'))
  assert.ok(hotGameIds(db, new Date(Date.now() + 40 * 86400e3), []).size === 0)
  assert.equal(hotGameIds(db, new Date(), Array.from({ length: HOT_MAX + 1 }, (_, i) => `p${i}`)).size, HOT_MAX)
  // 30 minutes later a hot game's sources are due again; a cold game's and the shared press sources are not.
  db.prepare("UPDATE source_state SET last_fetched_at = ?").run(new Date(Date.now() - 30 * 60_000).toISOString())
  const r = await runIngest(deps, { hot: true })
  assert.ok(r.polled.some((id: string) => id.startsWith('dawnwalker')))
  assert.ok(!r.polled.some((id: string) => id === 'pushsquare-updates'))
})

test('roadmap 17: official non-patch posts become news headlines (title, date, url only); a patch post does not', async () => {
  const { db } = await setup()
  const rows = db.prepare("SELECT * FROM news WHERE game_id = 'dawnwalker'").all() as Record<string, any>[]
  const art = rows.find((r) => r.title === 'Community Update: art contest')!
  assert.ok(art)
  assert.deepEqual(Object.keys(art).sort(), ['game_id', 'published_at', 'source_id', 'title', 'url'])
  assert.ok(!rows.some((r) => /Hotfix|Update 1\.1$/.test(r.title)))
  assert.ok(newsOf(db, 'dawnwalker').every((n) => Object.keys(n).sort().join() === 'date,gameId,title,url,verification' && n.gameId === 'dawnwalker'))
})

test('coverage audit: a Steam-assumed PS5 row dated before the PS5 launch is dropped; official rows stay', async () => {
  const { db } = await setup()
  const row = (id: string) => db.prepare("SELECT 1 FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(id)
  assert.ok(row('dawnwalker@1.1.1'))
  db.prepare("UPDATE games SET ps5_release = '2099-01-01' WHERE id = 'dawnwalker'").run()
  const n = store.dropPreLaunchPs5(db)
  assert.ok(n >= 1)
  assert.equal(row('dawnwalker@1.1.1'), undefined)
  assert.ok(row('dawnwalker@1.1'), 'a press or official PS5 row is kept')
  assert.equal(store.dropPreLaunchPs5(db), 0)
})

test('prelaunch gate (r051): Steam-only official PS5 rows announced before launch are dropped; launch-day and day-before (timezone) patches and press rows stay', async () => {
  const { db } = await setup()
  const t = new Date().toISOString()
  db.prepare("UPDATE games SET ps5_release = '2023-09-06' WHERE id = 'dawnwalker'").run()
  const add = (id: string, at: string, src: string) => {
    db.prepare(`INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at) VALUES (?, 'dawnwalker', ?, ?, 'patch', 'studio', ?, '[]', ?, 'x', ?, ?)`).run(id, id, id, at, JSON.stringify([src]), t, t)
    db.prepare(`INSERT INTO platform_releases (release_id, platform, status, verification, live_at, updated_at) VALUES (?, 'ps5', 'live', 'official', NULL, ?)`).run(id, t)
  }
  add('dawnwalker@old', '2021-08-31T10:00:00.000Z', 'dawnwalker-steam')
  add('dawnwalker@launch', '2023-09-06T08:00:00.000Z', 'dawnwalker-steam')
  add('dawnwalker@eve', '2023-09-05T23:00:00.000Z', 'dawnwalker-steam')
  add('dawnwalker@press', '2021-08-31T10:00:00.000Z', 'pushsquare')
  add('dawnwalker@nosrc', '2021-08-31T10:00:00.000Z', 'x')
  db.prepare("UPDATE releases SET source_ids = '[]' WHERE id = 'dawnwalker@nosrc'").run()
  store.dropPreLaunchPs5(db)
  const has = (id: string) => !!db.prepare("SELECT 1 FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(id)
  assert.equal(has('dawnwalker@old'), false)
  assert.ok(has('dawnwalker@launch') && has('dawnwalker@eve') && has('dawnwalker@press'))
  assert.ok(has('dawnwalker@nosrc'), 'a release with no recorded source is not Steam-only')
})

test('trust audit (r050): with no PS5 date, Steam-assumed rows before the PS5 launch go; press-reported ones become PS4 updates without a PS5 version', async () => {
  const { db } = await setup()
  const t = new Date().toISOString()
  db.prepare("UPDATE games SET ps5_release = NULL WHERE id = 'dawnwalker'").run()
  const add = (id: string, at: string, sources: string[], verification: string, version: string | null) => {
    db.prepare(`INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at) VALUES (?, 'dawnwalker', ?, ?, 'patch', 'studio', ?, '[]', ?, 'x', ?, ?)`).run(id, id, id, at, JSON.stringify(sources), t, t)
    db.prepare(`INSERT INTO platform_releases (release_id, platform, status, verification, version, live_at, updated_at) VALUES (?, 'ps5', 'live', ?, ?, NULL, ?)`).run(id, verification, version && JSON.stringify({ value: version, verification, sourceId: sources[0], checkedAt: t }), t)
  }
  add('dawnwalker@steam-old', '2019-12-13T19:24:32.000Z', ['dawnwalker-steam'], 'assumed', null)
  add('dawnwalker@press-old', '2020-09-23T16:56:00.000Z', ['dawnwalker-steam', 'pushsquare'], 'reported', '01.004.000')
  add('dawnwalker@press-new', '2021-03-01T10:00:00.000Z', ['pushsquare'], 'reported', '01.005.000')
  assert.equal(store.dropPreLaunchPs5(db) >= 1, true)
  const since = new Map([[db.prepare("SELECT igdb_id FROM games WHERE id = 'dawnwalker'").get()!.igdb_id as number, '2015-05-19']])
  assert.equal(store.labelPreLaunchPs4(db, since), 1)
  const ps5 = (id: string) => db.prepare("SELECT version FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(id) as { version: string | null } | undefined
  const ps4 = (id: string) => (db.prepare('SELECT ps4 FROM releases WHERE id = ?').get(id) as { ps4: number }).ps4
  assert.equal(ps5('dawnwalker@steam-old'), undefined)
  assert.equal(ps4('dawnwalker@press-old'), 1)
  assert.equal(ps5('dawnwalker@press-old')!.version, null)
  assert.equal(ps4('dawnwalker@press-new'), 0)
  assert.ok(ps5('dawnwalker@press-new')!.version)
  assert.equal(store.labelPreLaunchPs4(db, since), 0, 'safe to run every ingest')
})

test('trust audit (r050): an unreadable or empty PS5 index fails closed, never reads as "no game had a PS4 release"', async () => {
  const { writeFileSync, mkdtempSync } = await import('node:fs')
  const { tmpdir } = await import('node:os')
  const { join } = await import('node:path')
  const dir = mkdtempSync(join(tmpdir(), 'idx-'))
  assert.equal(ps4SinceFromIndex(new URL('file:///nonexistent/ps5-index.json')), undefined)
  writeFileSync(join(dir, 'empty.json'), JSON.stringify({ games: [{ i: 1, n: 'A' }] }))
  assert.equal(ps4SinceFromIndex(new URL(`file://${join(dir, 'empty.json')}`)), undefined)
  writeFileSync(join(dir, 'ok.json'), JSON.stringify({ games: [{ i: 7, n: 'B', b: '2019-01-01' }] }))
  assert.equal(ps4SinceFromIndex(new URL(`file://${join(dir, 'ok.json')}`))?.get(7), '2019-01-01')
  assert.ok(ps4SinceFromIndex()?.size, 'the real bundled index is readable')
})

test('trust audit (r050): a day-one patch within a week of the PS5 release is never relabelled PS4; earlier press rows of a PS4 game are', async () => {
  const { db } = await setup()
  const t = new Date().toISOString()
  db.prepare("UPDATE games SET ps5_release = '2026-07-10' WHERE id = 'dawnwalker'").run()
  const add = (id: string, at: string) => {
    db.prepare(`INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at) VALUES (?, 'dawnwalker', ?, ?, 'patch', 'studio', ?, '[]', '["pushsquare"]', 'x', ?, ?)`).run(id, id, id, at, t, t)
    db.prepare(`INSERT INTO platform_releases (release_id, platform, status, verification, live_at, updated_at) VALUES (?, 'ps5', 'live', 'reported', NULL, ?)`).run(id, t)
  }
  add('dawnwalker@older', '2024-12-23T15:00:00.000Z')
  add('dawnwalker@dayone', '2026-07-05T10:00:00.000Z')
  const igdb = db.prepare("SELECT igdb_id FROM games WHERE id = 'dawnwalker'").get()!.igdb_id as number
  assert.equal(store.labelPreLaunchPs4(db, new Map()), 0, 'a game with a PS5 date and no PS4 release is never relabelled')
  assert.equal(store.labelPreLaunchPs4(db, new Map([[igdb, '2020-01-01']])), 1)
  const ps4 = (id: string) => (db.prepare('SELECT ps4 FROM releases WHERE id = ?').get(id) as { ps4: number }).ps4
  assert.equal(ps4('dawnwalker@older'), 1)
  assert.equal(ps4('dawnwalker@dayone'), 0)
})

// Roadmap duplicate audit: the same patch seen as "1.4" by the press and "1.4.0" by Steam is one release.
const spelling = async (steamTitle: string, pressTitle: string, steamHoursAgo = 30, pressHoursAgo = 28) => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260': steamNews([{ gid: '1', title: steamTitle, date: recent(steamHoursAgo), contents: 'Notes.[list][*]Fixed a crash[/list]', tags: ['patchnotes'] }]),
    'https://www.pushsquare.com/news/dw': pressArticle(pressTitle, 'The patch is 3.5GB on PS5 and brings it to version 01.004.000.'),
    'https://www.pushsquare.com/tags/updates': pressIndexPage([{ title: pressTitle, path: 'news/dw', date: recent(pressHoursAgo), tags: ['PS5', 'Dawnwalker', 'Updates'] }]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  await runIngest(deps)
  return db
}
const dawnwalkerIds = (db: ReturnType<typeof openDb>) => (db.prepare("SELECT id FROM releases WHERE game_id = 'dawnwalker' ORDER BY id").all() as { id: string }[]).map((r) => r.id)

test('a press announcement older than 30 days reads as live only when a later release is live; a delayed one stays announced; a fresh one stays announced', async () => {
  const ps5 = (db: ReturnType<typeof openDb>, id: string) => store.getPlatformRow(db, id, 'ps5')?.status
  // Steam patch 1.5 is the earlier release, so nothing came after the announced 1.9: it stays announced.
  const delayed = await spelling('The Blood of Dawnwalker - Update 1.5', 'Dawnwalker PS5 Update 1.9 Will Arrive Next Week', 100 * 24, 90 * 24)
  assert.equal(ps5(delayed, 'dawnwalker@1.9'), 'announced')
  // Steam patch 1.5 landed after the announcement and is live: the old announcement has happened.
  const settled = await spelling('The Blood of Dawnwalker - Update 1.5', 'Dawnwalker PS5 Update 1.9 Will Arrive Next Week', 80 * 24, 90 * 24)
  assert.equal(ps5(settled, 'dawnwalker@1.9'), 'live')
  assert.equal(store.settleOldAnnouncements(settled), 0, 'idempotent')
  const fresh = await spelling('The Blood of Dawnwalker - Update 1.5', 'Dawnwalker PS5 Update 1.8 Will Arrive Next Week', 20, 28)
  assert.equal(ps5(fresh, 'dawnwalker@1.8'), 'announced')
})

test('a blocked source is retried once a day and the block clears on success; robots.txt is still honoured on the retry', async () => {
  const blockedAt = (db: ReturnType<typeof openDb>, hoursAgo: number) =>
    db.prepare("INSERT OR REPLACE INTO source_state (source_id, last_fetched_at, last_status, last_error, blocked, fail_streak) VALUES ('pushsquare', ?, 403, 'x', 1, 0)").run(new Date(Date.now() - hoursAgo * 3600e3).toISOString())
  const state = (db: ReturnType<typeof openDb>) => db.prepare("SELECT blocked, last_status FROM source_state WHERE source_id = 'pushsquare'").get() as { blocked: number; last_status: number }
  const run = async (db: ReturnType<typeof openDb>, routes: Record<string, string | { status: number; body?: string }> = {}) => {
    const deps = { db, fetchFn: fakeFetch({ 'https://www.pushsquare.com/tags/updates': pressIndexPage([]), ...routes }), igdb: null }
    await seedGames(deps)
    return runIngest(deps, { force: true })
  }
  const recent1 = openDb(':memory:')
  await seedGames({ db: recent1, fetchFn: fakeFetch({}), igdb: null })
  blockedAt(recent1, 1)
  assert.ok((await run(recent1)).skipped.includes('pushsquare'), 'blocked an hour ago: not asked again')
  assert.equal(state(recent1).blocked, 1)
  const old = openDb(':memory:')
  await seedGames({ db: old, fetchFn: fakeFetch({}), igdb: null })
  blockedAt(old, 25)
  assert.ok((await run(old)).polled.includes('pushsquare'), 'blocked over a day ago: one retry')
  assert.deepEqual({ ...state(old) }, { blocked: 0, last_status: 200 })
  const robots = openDb(':memory:')
  await seedGames({ db: robots, fetchFn: fakeFetch({}), igdb: null })
  blockedAt(robots, 25)
  clearRobotsCache()
  const r = await run(robots, { 'https://www.pushsquare.com/robots.txt': 'User-agent: *\nDisallow: /' })
  clearRobotsCache()
  assert.ok(!r.polled.includes('pushsquare'))
  assert.equal(state(robots).blocked, 1, 'a robots.txt disallow keeps it blocked')
})

test('the same version number far apart is two patches: a press report keeps its own release (PS5 1.4 in the past, the later 1.4.0 from Steam)', async () => {
  const db = await spelling('The Blood of Dawnwalker - Update 1.4', 'Dawnwalker PS5 Update 1.4 Out Now', 100 * 24, 300 * 24)
  const ids = dawnwalkerIds(db)
  assert.equal(ids.length, 2, ids.join())
  const press = ids.find((i) => i !== 'dawnwalker@1.4')!
  assert.match(press, /^dawnwalker@1\.4-\d{4}-\d{2}-\d{2}$/)
  assert.equal(getRelease(db, press)!.displayName, 'Update 1.4')
  assert.equal(store.getPlatformRow(db, 'dawnwalker@1.4', 'ps5')?.verification, 'assumed', 'the later Steam patch is untouched by the old press report')
  assert.equal(store.getPlatformRow(db, press, 'ps5')?.verification, 'reported')
})

test('one patch under two spellings of its version is one release; its PS5 facts and sources fold in', async () => {
  const db = await spelling('The Blood of Dawnwalker - Update 1.4.0', 'Dawnwalker PS5 Update 1.4 Out Now')
  assert.deepEqual(dawnwalkerIds(db), ['dawnwalker@1.4.0'])
  const r = getRelease(db, 'dawnwalker@1.4.0')!
  assert.deepEqual(r.sourceIds.sort(), ['dawnwalker-steam', 'pushsquare'])
  const ps5 = r.platforms.find((p) => p.platform === 'ps5')!
  assert.equal(ps5.version?.value, '01.004.000')
  assert.equal(ps5.verification, 'reported')
})

test('the same spelling difference with the press first, and a studio post later, still gives one release', async () => {
  const db = await spelling('The Blood of Dawnwalker - Update 1.4.0', 'Dawnwalker PS5 Update 1.4 Out Now', 20, 30)
  assert.equal(dawnwalkerIds(db).length, 1)
})

test('a press-only duplicate stored before this rule is folded into the real release', async () => {
  const db = await spelling('The Blood of Dawnwalker - Update 1.4.0', 'Dawnwalker PS5 Update 1.4 Out Now')
  const real = getRelease(db, 'dawnwalker@1.4.0')!
  const t = new Date().toISOString()
  db.prepare(`INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at) VALUES ('dawnwalker@1.4', 'dawnwalker', '1.4', 'Update 1.4', 'silent', 'inferred', ?, '[]', '["pushsquare"]', 'x', ?, ?)`).run(real.announcedAt, t, t)
  db.prepare(`INSERT INTO platform_releases (release_id, platform, status, version, size_bytes, live_at, bundles, verification, updated_at) VALUES ('dawnwalker@1.4', 'ps5', 'live', NULL, NULL, NULL, '[]', 'reported', ?)`).run(t)
  assert.equal(store.mergeSilentDuplicates(db), 1)
  assert.deepEqual(dawnwalkerIds(db), ['dawnwalker@1.4.0'])
  assert.equal(store.mergeSilentDuplicates(db), 0)
})

// Cyberpunk 2.5 (bug-100 follow-up): the studio's post made Update 2.5 with its notes; Push Square reported the PS5 build 02.500.200 a week
// later as a date-named "PS5 update" with no notes, which then led the page and the coverage measure. Same console build = same patch.
test('a press-only row with the same PS5 build as an earlier release (up to 21 days before) folds into it; a different build does not', () => {
  const db = openDb(':memory:')
  const t = new Date().toISOString()
  db.prepare("INSERT INTO games (id, name, igdb_id, created_at) VALUES ('cyberpunk-2077', 'Cyberpunk 2077', 1877, ?)").run(t)
  const ins = (id: string, key: string, kind: string, at: string, build: string | null) => {
    db.prepare(`INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at) VALUES (?, 'cyberpunk-2077', ?, ?, ?, 'inferred', ?, '[]', '["x"]', ?, ?, ?)`).run(id, key, key, kind, at, id, t, t)
    db.prepare(`INSERT INTO platform_releases (release_id, platform, status, version, size_bytes, live_at, bundles, verification, updated_at) VALUES (?, 'ps5', 'live', ?, NULL, NULL, '[]', 'reported', ?)`).run(id, build ? JSON.stringify({ value: build, verification: 'reported', sourceId: 'ps5-builds', checkedAt: t }) : null, t)
  }
  ins('cyberpunk-2077@2.5', '2.5', 'major', '2026-10-20T10:00:00.000Z', '02.500.200')
  ins('cyberpunk-2077@major-2026-10-27', 'major-2026-10-27', 'silent', '2026-10-27T17:15:00.000Z', '02.500.200')
  ins('cyberpunk-2077@major-2026-12-01', 'major-2026-12-01', 'silent', '2026-12-01T10:00:00.000Z', '02.600.000')
  assert.equal(store.mergeSilentDuplicates(db), 1)
  assert.deepEqual((db.prepare("SELECT id FROM releases ORDER BY id").all() as { id: string }[]).map((r) => r.id), ['cyberpunk-2077@2.5', 'cyberpunk-2077@major-2026-12-01'])
})

test('"Patch 10.2" and "Patch 10.2.0" months apart are different patches; "2.0" is not "2"', async () => {
  const { versionIdentity, equivalentRelease } = store
  assert.equal(versionIdentity('1.4.0'), versionIdentity('1.4'))
  assert.equal(versionIdentity('1.4.0.0'), '1.4')
  assert.equal(versionIdentity('2.0'), '2.0')
  assert.notEqual(versionIdentity('1.4.1'), versionIdentity('1.4'))
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  const t = new Date().toISOString()
  db.prepare(`INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at) VALUES ('dawnwalker@10.2.0', 'dawnwalker', '10.2.0', 'Patch 10.2.0', 'patch', 'studio', '2026-09-15T15:07:00.000Z', '[]', '[]', 'x', ?, ?)`).run(t, t)
  assert.equal(equivalentRelease(db, 'dawnwalker', '10.2', '2026-10-29T15:06:00.000Z'), undefined)
  assert.equal(equivalentRelease(db, 'dawnwalker', '10.2', '2026-09-16T15:06:00.000Z')?.id, 'dawnwalker@10.2.0')
})

test('core-pc-only-13: a version number reused over a year later is a new patch, and its hotfixes join it (Hades II "Patch 2")', async () => {
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  const t = new Date().toISOString()
  db.prepare(`INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at) VALUES ('dawnwalker@2', 'dawnwalker', '2', 'Patch 2', 'patch', 'studio', '2024-06-04T18:32:02.000Z', '[]', '[]', 'x', ?, ?)`).run(t, t)
  const key = (at: string) => store.recycledVersionKey(db, 'dawnwalker', '2', at, 365)
  assert.equal(key('2024-06-20T10:00:00.000Z'), '2', 'a hotfix weeks later is the same patch')
  assert.equal(key('2026-04-14T16:07:13.000Z'), '2-2026-04-14', 'two years later is a new patch, dated')
  assert.equal(key('2026-04-14T16:07:13.000Z'), '2-2026-04-14')
  db.prepare(`INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at) VALUES ('dawnwalker@2-2026-04-14', 'dawnwalker', '2-2026-04-14', 'Patch 2', 'patch', 'studio', '2026-04-14T16:07:13.000Z', '[]', '[]', 'x', ?, ?)`).run(t, t)
  assert.equal(key('2026-07-28T10:00:00.000Z'), '2-2026-04-14', 'its hotfix months later joins the new patch, not the 2024 one')
  assert.equal(store.recycledVersionKey(db, 'dawnwalker', '3', '2026-07-28T10:00:00.000Z', 365), '3', 'an unused number is unchanged')
})

test('alert copy, Terry\'s pick (8 Dec 2026): a title saying what happened, the game named once in the body, nothing quoted', () => {
  assert.deepEqual(alertCopy('Dawnwalker'), { title: 'New PS5 update', body: 'Dawnwalker has a new PS5 update.' })
  assert.deepEqual(alertCopy('Assassin\'s Creed Valhalla', false, 'Update 1.8.0'),
    { title: 'New PS5 update', body: 'No patch notes found yet for Assassin\u2019s Creed Valhalla Update 1.8.0.' })
  assert.deepEqual(notesAddedCopy('The Blood of Dawnwalker', 'Update 1.1'), { title: 'Notes added', body: 'The Blood of Dawnwalker Update 1.1 now has patch notes.' })
  // A display name that starts with the game's name is not doubled; an empty one leaves just the game.
  assert.equal(notesAddedCopy('Elden Ring', 'Elden Ring Patch 1.17').body, 'Elden Ring Patch 1.17 now has patch notes.')
  assert.equal(notesAddedCopy('Elden Ring').body, 'Elden Ring now has patch notes.')
  // No "See what changed." anywhere (HIG: no task instructions).
  for (const c of [alertCopy('X'), alertCopy('X', false, 'Patch 2'), notesAddedCopy('X', 'Patch 2')]) assert.ok(!/See what changed/.test(c.body))
  // Iris (8 Dec 2026): a long game name is never cut by us. Over 110 characters the update's name is dropped, never the game's.
  const longName = 'Game: The Strongest Job Is Apparently Not a Hero, So I Took a Quiet Life Among the Villagers and the Fields Anyway'
  assert.equal(alertCopy(longName).body, `${longName} has a new PS5 update.`)
  assert.equal(alertCopy(longName, false, 'Update 1.0.4').body, `No patch notes found yet for ${longName}.`)
  assert.equal(notesAddedCopy(longName, 'Update 1.0.4').body, `Patch notes for ${longName} are here.`)
  assert.ok(notesAddedCopy('Assassin\'s Creed Valhalla', 'Update 1.8.0').body.length <= MAX_ALERT_BODY)
})

test('alert copy for an update seen only on Steam (assumed or pending): "New update", out on PC and likely on PS5', () => {
  for (const v of ['assumed', 'pending']) {
    assert.deepEqual(alertCopy('EA Sports FC 27', true, 'Update 1.3.1', v), { title: 'New update', body: 'EA Sports FC 27 Update 1.3.1 is out on PC and likely on PS5.' })
    // With or without notes, the same words: the likely state leads.
    assert.deepEqual(alertCopy('EA Sports FC 27', false, 'Update 1.3.1', v), { title: 'New update', body: 'EA Sports FC 27 Update 1.3.1 is out on PC and likely on PS5.' })
  }
  // Confirmed updates keep "New PS5 update".
  for (const v of ['official', 'reported', undefined]) assert.equal(alertCopy('Fortnite', true, 'Update 44.00', v).title, 'New PS5 update')
  const longName = 'Game: The Strongest Job Is Apparently Not a Hero, So I Took a Quiet Life Among the Villagers and the Fields Anyway'
  assert.equal(alertCopy(longName, true, 'Update 1.0.4', 'assumed').body, `${longName} is out on PC and likely on PS5.`)
})

test('headline: text before a colon, 60 characters at a word boundary, ellipsis only when cut', () => {
  assert.equal(headlineOf('Added photo mode'), 'Added photo mode')
  assert.equal(headlineOf('Photo mode: capture every fight in the dark forest'), 'Photo mode')
  const long = 'Added a brand new endless survival mode with daily challenges and leaderboards for every player'
  const h = headlineOf(long)!
  assert.ok(h.length <= 60 && h.endsWith('…') && !h.slice(0, -1).endsWith(' '))
  assert.ok(long.startsWith(h.slice(0, -1)))
  assert.equal(headlineOf('x'.repeat(59)), 'x'.repeat(59))
  assert.equal(headlineOf(undefined), null)
  assert.equal(headlineOf(': nothing before'), null)
})

test('data audit: a later post for the same release never moves a Steam-assumed PS5 date later', async () => {
  const { db } = await setup()
  const ps5 = () => store.getPlatformRow(db, 'dawnwalker@1.1.1', 'ps5')!
  const live = () => JSON.parse(ps5().live_at as string).value as string
  const first = live()
  // A second Steam-assumed write with a later date keeps the first.
  store.upsertPlatform(db, 'dawnwalker@1.1.1', 'ps5', { status: 'live', verification: 'assumed', liveAt: store.field(new Date(Date.parse(first) + 3 * 86400e3).toISOString(), 'assumed', 'dawnwalker-steam') })
  assert.equal(live(), first)
})

test('news: Push Square headlines that name a tracked game are Reported news (title, date, link); its patch and unrelated items are not', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://www.pushsquare.com/feeds/latest': rss([
      { title: 'The Blood of Dawnwalker gets a free photo mode next week', link: 'https://www.pushsquare.com/news/2026/11/dawnwalker-photo-mode', date: recent(3), body: '<p>Long article text that must never be stored.</p>' },
      { title: 'Dawnwalker Update 1.2 patch notes', link: 'https://www.pushsquare.com/news/2026/11/dawnwalker-1-2', date: recent(2), body: '<p>x</p>' },
      { title: 'Some other game announced', link: 'https://www.pushsquare.com/news/2026/11/other', date: recent(1), body: '<p>y</p>' },
    ]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  await runIngest(deps, { force: true })
  const items = newsOf(db, 'dawnwalker').filter((n) => n.url.includes('pushsquare'))
  assert.equal(items.length, 2) // photo mode headline and the patch-titled headline are both news here
  assert.ok(items.every((n) => n.verification === 'reported'))
  assert.deepEqual(Object.keys(items[0]!).sort(), ['date', 'gameId', 'title', 'url', 'verification'])
  assert.ok(!JSON.stringify(items).includes('Long article text'))
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM news WHERE url LIKE '%other%'").get()!.n, 0)
  assert.ok(!db.prepare("SELECT 1 FROM releases WHERE game_id = 'dawnwalker' AND source_ids LIKE '%pushsquare-news%'").get(), 'the news feed never makes a release')
})

test('bug-213: a headline goes to the game with the longest name it contains, and old misfiled rows leave', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://www.pushsquare.com/feeds/latest': rss([
      { title: 'Path of Exile 2 gets a huge update', link: 'https://www.pushsquare.com/news/2026/12/poe2', date: recent(1), body: '<p>x</p>' },
      { title: 'Path of Exile starts a new league', link: 'https://www.pushsquare.com/news/2026/12/poe1', date: recent(1), body: '<p>x</p>' },
    ]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  // A row filed before the rule: the Path of Exile 2 headline under Path of Exile.
  store.addNews(db, 'path-of-exile', { url: 'https://old.test/poe2', title: 'Path of Exile 2 servers are up', publishedAt: recent(2), sourceId: 'pushsquare-news' })
  await runIngest(deps, { force: true })
  assert.deepEqual(newsOf(db, 'poe2').map((n) => n.url), ['https://www.pushsquare.com/news/2026/12/poe2'])
  assert.deepEqual(newsOf(db, 'path-of-exile').map((n) => n.url), ['https://www.pushsquare.com/news/2026/12/poe1'], 'the misfiled row left, the real one stayed')
})

test('bug-195: press headlines reach GTA VI by its short name; a different numbered title does not match', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://www.pushsquare.com/feeds/latest': rss([
      { title: "GTA 6 Is Already the PS5's Best-Selling Game", link: 'https://www.pushsquare.com/news/2026/12/gta-6', date: recent(1), body: '<p>x</p>' },
      { title: 'Grand Theft Auto V gets nothing new', link: 'https://www.pushsquare.com/news/2026/12/gta-5', date: recent(1), body: '<p>x</p>' },
    ]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  await runIngest(deps, { force: true })
  const gta = newsOf(db, 'gta-vi')
  assert.equal(gta.length, 1)
  assert.equal(gta[0]!.verification, 'reported')
  assert.ok(!gta.some((n) => n.url.includes('gta-5')))
})

// Terry 2026-11-09: News is not just Steam and Push Square; PC Gamer, IGN, Polygon, GameSpot and GamesRadar+ feed it too,
// headline only, marked Reported, and never a release.
test('press outlet news feeds add Reported headlines for a tracked game and never make a release', async () => {
  const db = openDb(':memory:')
  const outlets = {
    'https://www.pcgamer.com/rss/': 'pcgamer',
    'https://feeds.feedburner.com/ign/games-all': 'ign',
    'https://www.polygon.com/feed/': 'polygon',
    'https://www.gamespot.com/feeds/news/': 'gamespot',
    'https://www.gamesradar.com/feeds.xml': 'gamesradar',
  }
  const fetchFn = fakeFetch(
    Object.fromEntries(
      Object.entries(outlets).map(([url, id]) => [
        url,
        rss([
          { title: `The Blood of Dawnwalker patch notes and photo mode (${id})`, link: `https://${id}.example/dawnwalker`, date: recent(2), body: '<p>Article text that must never be stored.</p>' },
          { title: `Unrelated game news (${id})`, link: `https://${id}.example/other`, date: recent(1), body: '<p>y</p>' },
        ]),
      ]),
    ),
  )
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  await runIngest(deps, { force: true })
  const items = newsOf(db, 'dawnwalker').filter((n) => n.url.endsWith('.example/dawnwalker'))
  assert.equal(items.length, 5)
  assert.ok(items.every((n) => n.verification === 'reported'))
  assert.ok(!JSON.stringify(items).includes('Article text'))
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM news WHERE url LIKE '%/other'").get()!.n, 0)
  assert.ok(!db.prepare("SELECT 1 FROM releases WHERE game_id = 'dawnwalker' AND source_ids LIKE '%-news%'").get(), 'a news feed never makes a release')
})

// Nadia 2026-11-11 (r054-news-promo-merch-filter): sale and merch headlines are not news. Hidden titles are logged for Quinn;
// a patch is never judged here (it never reaches the news table), and a headline with a change word is kept.
test('sale and merch headlines are hidden from news and logged; announcements stay', async () => {
  const db = openDb(':memory:')
  const log: string[] = []
  const fetchFn = fakeFetch({
    'https://www.pushsquare.com/feeds/latest': rss([
      { title: 'Get 20% Off The Blood of Dawnwalker This Week', link: 'https://www.pushsquare.com/news/2026/11/dawnwalker-sale', date: recent(4), body: '<p>x</p>' },
      { title: 'The Blood of Dawnwalker Merch You Might Have Missed', link: 'https://www.pushsquare.com/news/2026/11/dawnwalker-merch', date: recent(3), body: '<p>x</p>' },
      { title: 'The Blood of Dawnwalker gets a free photo mode next week', link: 'https://www.pushsquare.com/news/2026/11/dawnwalker-photo-mode', date: recent(2), body: '<p>x</p>' },
      { title: 'The Blood of Dawnwalker fixes the 30% off store price bug', link: 'https://www.pushsquare.com/news/2026/11/dawnwalker-price-fix', date: recent(1), body: '<p>x</p>' },
    ]),
  })
  const deps = { db, fetchFn, igdb: null, log: (m: string) => log.push(m) }
  await seedGames(deps)
  await runIngest(deps, { force: true })
  const titles = newsOf(db, 'dawnwalker').filter((n) => n.url.includes('pushsquare')).map((n) => n.title)
  assert.deepEqual(titles.sort(), ['The Blood of Dawnwalker fixes the 30% off store price bug', 'The Blood of Dawnwalker gets a free photo mode next week'])
  const hidden = log.filter((l) => l.startsWith('news hidden (promo) dawnwalker:'))
  assert.equal(hidden.length, 2)
  assert.ok(hidden.some((l) => l.includes('20% Off')) && hidden.some((l) => l.includes('Merch')))
  assert.ok(log.some((l) => l === 'ingest: news hidden (promo) 2 new, 0 pruned'), 'the job log carries the hidden count')
})

// Quinn (#461): Steam posts are markSeen, so the 446 rows stored before the rule would stay in the feed. The prune pass at
// ingest deletes stored headlines the rule now hides and logs each one; a kept headline is untouched.
test('ingest prunes stored sale and merch headlines and logs them', async () => {
  const db = openDb(':memory:')
  const log: string[] = []
  const deps = { db, fetchFn: fakeFetch({}), igdb: null, log: (m: string) => log.push(m) }
  await seedGames(deps)
  store.addNews(db, 'dawnwalker', { url: 'https://store.steampowered.com/news/app/1/view/1', title: 'Get 20% Off The Blood of Dawnwalker', publishedAt: recent(3), sourceId: 'dawnwalker-steam' })
  store.addNews(db, 'dawnwalker', { url: 'https://store.steampowered.com/news/app/1/view/2', title: 'Dawnwalker Vinyl Is Coming Soon!', publishedAt: recent(2), sourceId: 'dawnwalker-steam' })
  store.addNews(db, 'dawnwalker', { url: 'https://store.steampowered.com/news/app/1/view/3', title: 'One Million Copies Sold!', publishedAt: recent(1), sourceId: 'dawnwalker-steam' })
  await runIngest(deps, { force: true })
  assert.deepEqual(newsOf(db, 'dawnwalker').map((n) => n.title), ['One Million Copies Sold!'])
  assert.equal(log.filter((l) => l.startsWith('news hidden (promo, pruned) dawnwalker:')).length, 2)
  assert.ok(log.some((l) => l === 'ingest: news hidden (promo) 0 new, 2 pruned'))
})

// Terry 2026-11-06: PS4 games play on PS5, so a PS4 patch for a game with no native PS5 version counts, labelled ps4.
test('a PS4 patch post for a backward-compatible game is a labelled PS4 update; a native PS5 game ignores PS4 posts after its launch', async () => {
  const title = 'Dawnwalker PS4 Patch 1.9 Out Now'
  const build = async (ps5Release: string | null) => {
    const db = openDb(':memory:')
    const fetchFn = fakeFetch({
      'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260': steamNews([]),
      'https://www.pushsquare.com/news/dw4': pressArticle(title, 'The patch is 1.2GB on PS4.'),
      'https://www.pushsquare.com/tags/updates': pressIndexPage([{ title, path: 'news/dw4', date: recent(50), tags: ['PS4', 'Dawnwalker', 'Updates'] }]),
    })
    const deps = { db, fetchFn, igdb: null }
    await seedGames(deps)
    db.prepare('UPDATE games SET ps5_release = ? WHERE id = ?').run(ps5Release, 'dawnwalker')
    await runIngest(deps)
    return db
  }
  const compat = await build(null)
  const r = getRelease(compat, 'dawnwalker@1.9')!
  assert.equal(r.ps4, true)
  assert.equal(r.displayName.includes('PS5'), false)
  assert.equal(r.platforms.find((p) => p.platform === 'ps5')!.verification, 'reported')
  assert.equal(store.dropPreLaunchPs5(compat), 0)
  const native = await build('2020-01-01')
  assert.equal(getRelease(native, 'dawnwalker@1.9'), null)
})

// Quinn's review of the PS4 history rule (#280).
const ps4World = async (posts: { title: string; body?: string; hoursAgo: number; tags?: string[] }[], ps5Release: string | null) => {
  const db = openDb(':memory:')
  const pages: Record<string, unknown> = {
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260': steamNews([]),
  }
  posts.forEach((p, i) => (pages[`https://www.pushsquare.com/news/p${i}`] = pressArticle(p.title, p.body ?? 'The patch is 1.2GB.')))
  pages['https://www.pushsquare.com/tags/updates'] = pressIndexPage(posts.map((p, i) => ({ title: p.title, path: `news/p${i}`, date: recent(p.hoursAgo), tags: p.tags ?? ['PS4', 'Dawnwalker', 'Updates'] })))
  const deps = { db, fetchFn: fakeFetch(pages as never), igdb: null }
  await seedGames(deps)
  db.prepare('UPDATE games SET ps5_release = ? WHERE id = ?').run(ps5Release, 'dawnwalker')
  await runIngest(deps)
  return db
}

test('a PS4 build number is never the PS5 version', async () => {
  const db = await ps4World([{ title: 'Dawnwalker PS4 Patch 1.9 Out Now', body: 'Brings the game to Ver. 1.005.000 on PS4.', hoursAgo: 50 }], null)
  const r = getRelease(db, 'dawnwalker@1.9')!
  assert.equal(r.ps4, true)
  assert.equal(r.platforms.find((p) => p.platform === 'ps5')!.version, null)
})

test('a PS4 post is kept when it predates the native PS5 release and ignored after it', async () => {
  const launch = new Date(Date.now() - 20 * 86400e3).toISOString().slice(0, 10)
  const db = await ps4World([
    { title: 'Dawnwalker PS4 Patch 1.8 Out Now', hoursAgo: 24 * 40 },
    { title: 'Dawnwalker PS4 Patch 1.9 Out Now', hoursAgo: 24 * 5 },
  ], launch)
  assert.equal(getRelease(db, 'dawnwalker@1.8')?.ps4, true)
  assert.equal(getRelease(db, 'dawnwalker@1.9'), null)
})

test('a title naming PS4 and PS5 is a PS5 post, not labelled ps4; a PS5 report joining a ps4 release clears the label', async () => {
  const db = await ps4World([{ title: 'Dawnwalker PS5, PS4 Patch 1.9 Out Now', hoursAgo: 50, tags: ['PS5', 'PS4', 'Dawnwalker', 'Updates'] }], null)
  assert.equal(getRelease(db, 'dawnwalker@1.9')?.ps4, undefined)
  const labelled = await ps4World([{ title: 'Dawnwalker PS4 Patch 1.9 Out Now', hoursAgo: 50 }], null)
  assert.equal(getRelease(labelled, 'dawnwalker@1.9')?.ps4, true)
  labelled.prepare("UPDATE releases SET ps4 = 1 WHERE id = 'dawnwalker@1.9'").run()
  const deps = { db: labelled, fetchFn: fakeFetch({
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260': steamNews([]),
    'https://www.pushsquare.com/news/n': pressArticle('Dawnwalker PS5 Patch 1.9 Out Now', 'The patch is 3GB on PS5.'),
    'https://www.pushsquare.com/tags/updates': pressIndexPage([{ title: 'Dawnwalker PS5 Patch 1.9 Out Now', path: 'news/n', date: recent(40), tags: ['PS5', 'Dawnwalker', 'Updates'] }]),
  } as never), igdb: null }
  labelled.prepare("DELETE FROM source_state").run()
  await runIngest(deps, { force: true })
  assert.equal(getRelease(labelled, 'dawnwalker@1.9')?.ps4, undefined)
})

test('a PS4-only post from an RSS feed is labelled ps4, not stored as a PS5 update', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260': steamNews([]),
    'https://www.playstationlifestyle.net/feed': rss([{ title: 'Dawnwalker PS4 Patch 1.9 Is Out Now', link: 'https://www.playstationlifestyle.net/dw19', date: recent(50), body: '<p>Patch 1.9 is 1GB.</p>' }]),
  } as never)
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  await runIngest(deps)
  assert.equal(getRelease(db, 'dawnwalker@1.9')?.ps4, true)
})

const fakeIgdb = (info: Record<string, unknown>) =>
  ({ byId: async () => ({ igdbId: 1, coverImageId: 'c', artworkImageId: 'a', squareCoverImageId: null, steamAppId: null, firstRelease: null, ps5Release: '2024-12-06', ps5ReleasePrecision: null, eaSince: null, fullRelease: null, fullReleasePrecision: null, ...info }), bySteamAppId: async () => null }) as never

test('early access before a later 1.0 is stored from IGDB and shown as eaSince/fullRelease while the 1.0 is ahead (r052)', async () => {
  const db = openDb(':memory:')
  const future = new Date(Date.now() + 30 * 86400_000).toISOString().slice(0, 10)
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: fakeIgdb({ eaSince: '2024-12-06', fullRelease: future, fullReleasePrecision: 'year' }) })
  const g = store.gameFromRow(store.getGameRow(db, 'poe2')!)
  assert.equal(g.ps5Release, '2024-12-06')
  assert.equal(g.eaSince, '2024-12-06')
  assert.equal(g.fullRelease, future)
  assert.equal(g.fullReleasePrecision, 'year')
  // The day the 1.0 arrives the label fields go, without another IGDB fetch.
  db.prepare("UPDATE games SET full_release = ? WHERE id = 'poe2'").run(new Date().toISOString().slice(0, 10))
  const after = store.gameFromRow(store.getGameRow(db, 'poe2')!)
  assert.equal(after.eaSince, undefined)
  assert.equal(after.fullRelease, undefined)
  assert.equal(after.fullReleasePrecision, undefined)
  assert.equal(after.ps5Release, '2024-12-06')
})

test('a game last filled under older IGDB rules is asked again once, then left alone (igdb_rev)', async () => {
  const db = openDb(':memory:')
  let calls = 0
  const igdb = { byId: async () => (calls++, { igdbId: 1, coverImageId: 'c', artworkImageId: 'a', squareCoverImageId: null, steamAppId: null, firstRelease: null, ps5Release: '2020-01-01', ps5ReleasePrecision: null, eaSince: null, fullRelease: null, fullReleasePrecision: null }), bySteamAppId: async () => null } as never
  await seedGames({ db, fetchFn: fakeFetch({}), igdb })
  const first = calls
  assert.ok(first > 0)
  // A past PS5 date and art present: the old rule would not ask again.
  await seedGames({ db, fetchFn: fakeFetch({}), igdb })
  assert.equal(calls, first, 'second seed does not ask IGDB again')
  db.prepare('UPDATE games SET igdb_rev = 0').run()
  await seedGames({ db, fetchFn: fakeFetch({}), igdb })
  assert.equal(calls, first * 2, 'a row from before the rule change is refreshed')
})

// core-stale-43: Phasmophobia's "Announcing - Phasmophobia's December Update" (1 Dec 2026) teased an update launching 8 Dec and was
// stored as a live PS5 release. A teaser headline is news; a same-day post that says the update is available is still the release.
test('a teaser headline ("Announcing - ... December Update", launching later) is not a release; a same-day "now available" post is', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260': steamNews([
      { gid: '71', title: "Announcing - Dawnwalker's December Update", date: recent(6), contents: 'Our final update of the year will launch December 8th on PC and PS5 and bring a new region and a winter event.' },
      { gid: '72', title: 'December Update is now available', date: recent(4), contents: 'The December Update is now available on PC and PS5.[h2]Changes[/h2][list][*]Added the winter event[*]Fixed a crash[/list]', tags: ['patchnotes'] },
    ]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  await runIngest(deps)
  const releaseOf = (gid: string) => (db.prepare("SELECT release_id FROM seen_posts WHERE post_id = ?").get(gid) as { release_id: string | null } | undefined)?.release_id ?? null
  assert.equal(releaseOf('71'), null, 'the teaser makes no release')
  const live = getRelease(db, releaseOf('72')!)!
  assert.equal(live.platforms.find((p) => p.platform === 'ps5')!.status, 'live')
})

// core-stale-43: Psychonauts 2 showed a sale post and a Windows-only update as its newest PS5 updates.
test('a sale post tagged patch notes makes no release; an update "Released for Windows" gets no PS5 row', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260': steamNews([
      { gid: '81', title: 'Latest Update Released for Windows', date: recent(8), contents: 'New features for Windows:[list][*]Added Simplified Chinese[*]Fixed a crash[/list]', tags: ['patchnotes'] },
      { gid: '82', title: 'Dawnwalker artbook DLC and the best sale yet!', date: recent(4), contents: "We've placed it on sale plenty of times. That day is today.", tags: ['patchnotes'] },
    ]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  await runIngest(deps)
  const releaseOf = (gid: string) => (db.prepare('SELECT release_id FROM seen_posts WHERE post_id = ?').get(gid) as { release_id: string | null } | undefined)?.release_id ?? null
  assert.equal(releaseOf('82'), null, 'the sale post makes no release')
  const win = getRelease(db, releaseOf('81')!)!
  assert.equal(win.platforms.find((p) => p.platform === 'pc')!.status, 'live')
  assert.equal(win.platforms.find((p) => p.platform === 'ps5'), undefined)
})

// Where Winds Meet, 13 Nov 2026: "BABE WAKE UP it's the wwm anniversay update", an image-only post the day after Update 2.4's notes,
// made an empty release that hid 2.4 (102 items) as the game's newest PS5 update. The second case is an image-only "Out Now!"
// a day after its own patch notes, on another day than them.
const STEAM_DW = 'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260'
const notesBody = '[h2]Fixes[/h2][list][*]Fixed a crash[*]Fixed a softlock[/list]'
const releasesOf = (db: ReturnType<typeof openDb>) => (db.prepare(`SELECT id FROM releases WHERE game_id = 'dawnwalker' ORDER BY id`).all() as { id: string }[]).map((r) => r.id)

test('an empty post with no version joins the release its source gave notes for in the 3 days before', async () => {
  const db = openDb(':memory:')
  const deps = {
    db,
    igdb: null,
    fetchFn: fakeFetch({
      [STEAM_DW]: steamNews([
        { gid: '1', title: 'Update 2.4', date: recent(40), contents: `Update 2.4 is out now.${notesBody}`, tags: ['patchnotes'] },
        { gid: '2', title: "BABE WAKE UP it's the anniversary update", date: recent(20), contents: '', tags: ['workshop'] },
        { gid: '3', title: 'Showdown Update - Patch Notes', date: recent(200), contents: notesBody, tags: ['patchnotes'] },
        { gid: '4', title: 'Showdown Update - Out Now!', date: recent(170), contents: '[img]{STEAM_CLAN_IMAGE}/1/showdown.png[/img]' },
      ]),
    }),
  }
  await seedGames(deps)
  await runIngest(deps, { force: true, games: ['dawnwalker'] })
  const ids = releasesOf(db)
  assert.equal(ids.length, 2, ids.join(', '))
  assert.ok(ids.includes('dawnwalker@2.4'))
  const seen = (gid: string) => (db.prepare(`SELECT release_id FROM seen_posts WHERE post_id = ?`).get(gid) as { release_id: string }).release_id
  assert.equal(seen('2'), 'dawnwalker@2.4')
  assert.equal(seen('4'), seen('3'))
  // The joined release keeps its own name, date and notes.
  const r = getRelease(db, 'dawnwalker@2.4')!
  assert.equal(r.displayName, 'Update 2.4')
  assert.equal(r.announcedAt.slice(0, 13), recent(40).slice(0, 13))
  assert.ok(r.notes.flatMap((s) => s.items).some((i) => i.text === 'Fixed a softlock'))
})

test('a post with a body, a version, or more than 3 days after the noted release stays its own release', async () => {
  const db = openDb(':memory:')
  const deps = {
    db,
    igdb: null,
    fetchFn: fakeFetch({
      [STEAM_DW]: steamNews([
        { gid: '1', title: 'Update 2.4', date: recent(120), contents: `Update 2.4 is out now.${notesBody}`, tags: ['patchnotes'] },
        { gid: '2', title: 'Update 2.5', date: recent(110), contents: '', tags: ['patchnotes'] },
        { gid: '3', title: 'Halloween update', date: recent(100), contents: 'Pumpkins are back in every town.', tags: ['patchnotes'] },
        { gid: '4', title: 'Anniversary update', date: recent(20), contents: '' },
      ]),
    }),
  }
  await seedGames(deps)
  await runIngest(deps, { force: true, games: ['dawnwalker'] })
  // 2.4, 2.5 (a version), the Halloween post (a body) and the anniversary post (4 days after 2.4's notes): four releases.
  assert.equal(releasesOf(db).length, 4, releasesOf(db).join(', '))
})

test('backfill: the empty release an image post made under the old rules goes, and the post joins the noted release', async () => {
  const db = openDb(':memory:')
  const items = [
    { gid: '1', title: 'Update 2.4', date: recent(40), contents: `Update 2.4 is out now.${notesBody}`, tags: ['patchnotes'] },
    { gid: '2', title: "BABE WAKE UP it's the anniversary update", date: recent(20), contents: '', tags: ['workshop'] },
  ]
  const deps = { db, igdb: null, repairClaims: true, fetchFn: fakeFetch({ [STEAM_DW]: steamNews(items) }) }
  await seedGames(deps)
  // What the old rules stored: post 2 as its own empty release with an assumed PS5 row.
  const old = store.upsertRelease(db, { gameId: 'dawnwalker', versionKey: `major-${recent(20).slice(0, 10)}`, displayName: "BABE WAKE UP it's the anniversary update", kind: 'major', kindBasis: 'inferred', announcedAt: recent(20), notes: [], sourceId: 'dawnwalker-steam' })
  store.upsertPlatform(db, old.id, 'ps5', { status: 'live', verification: 'assumed', liveAt: store.field(recent(20), 'assumed', 'dawnwalker-steam') })
  store.markSeen(db, 'dawnwalker-steam', '2', old.id)
  await runIngest(deps, { force: true, games: ['dawnwalker'], until: recent(24 * 30) })
  assert.deepEqual(releasesOf(db), ['dawnwalker@2.4'])
  assert.equal((db.prepare(`SELECT COUNT(*) AS n FROM platform_releases WHERE release_id = ?`).get(old.id) as { n: number }).n, 0)
})

// bug-092: a backfill re-read whose only change is bracketed labels coming back replaces the stored notes, even with fewer items,
// so words an older parser deleted ("\[BIPOD]" stored as "\") return. Any other difference keeps the fuller notes.
test('backfill: a re-read that only brings bracketed labels back replaces the stored notes', async () => {
  const db = openDb(':memory:')
  const body = '[list][*]\\[BIPOD] FG42 bipod will clip through the player character hand[*]\\[RCON] V2 Client gets laggy after some time[/list]'
  const deps = { db, igdb: null, repairClaims: true, fetchFn: fakeFetch({ [STEAM_DW]: steamNews([{ gid: '1', title: 'Update 2.4', date: recent(40), contents: body, tags: ['patchnotes'] }]) }) }
  await seedGames(deps)
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const stored = [{ title: 'Changes', items: [item('\\ FG42 bipod will clip through the player character hand'), item('\\'), item('\\ V2 Client gets laggy after some time')] }]
  const old = store.upsertRelease(db, { gameId: 'dawnwalker', versionKey: '2.4', displayName: 'Update 2.4', kind: 'major', kindBasis: 'studio', announcedAt: recent(40), notes: stored, sourceId: 'dawnwalker-steam' })
  store.markSeen(db, 'dawnwalker-steam', '1', old.id)
  await runIngest(deps, { force: true, games: ['dawnwalker'], until: recent(24 * 30) })
  const notes = JSON.parse((db.prepare('SELECT notes FROM releases WHERE id = ?').get(old.id) as { notes: string }).notes)
  assert.deepEqual(notes.flatMap((s: { items: { text: string }[] }) => s.items.map((i) => i.text)), ['[BIPOD] FG42 bipod will clip through the player character hand', '[RCON] V2 Client gets laggy after some time'])
})

test('backfill: a shorter re-read with other words never replaces the stored notes', async () => {
  const db = openDb(':memory:')
  const body = '[list][*]\\[BIPOD] FG42 bipod will clip through the player character hand[/list]'
  const deps = { db, igdb: null, repairClaims: true, fetchFn: fakeFetch({ [STEAM_DW]: steamNews([{ gid: '1', title: 'Update 2.4', date: recent(40), contents: body, tags: ['patchnotes'] }]) }) }
  await seedGames(deps)
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const stored = [{ title: 'Changes', items: [item('Fixed a door'), item('Fixed a crash'), item('Added a map')] }]
  const old = store.upsertRelease(db, { gameId: 'dawnwalker', versionKey: '2.4', displayName: 'Update 2.4', kind: 'major', kindBasis: 'studio', announcedAt: recent(40), notes: stored, sourceId: 'dawnwalker-steam' })
  store.markSeen(db, 'dawnwalker-steam', '1', old.id)
  store.markSeen(db, 'dawnwalker-steam', '9', old.id)
  await runIngest(deps, { force: true, games: ['dawnwalker'], until: recent(24 * 30) })
  const notes = JSON.parse((db.prepare('SELECT notes FROM releases WHERE id = ?').get(old.id) as { notes: string }).notes)
  assert.equal(notes.flatMap((s: { items: unknown[] }) => s.items).length, 3)
})

// s-notes-arrived-alert (api.md "Notes arrived push"): a release that alerted with no notes gets one more full alert when they arrive.
test('notes arrived: one more alert when notes first appear after a no-notes alert; never twice, never after an alert with notes', async () => {
  const { prepareNotesArrived, preparePs5Push, notesCollapseId, queueNewPs5 } = await import('../src/push/notify.ts')
  const { db } = await setup()
  const t = new Date().toISOString()
  db.prepare("INSERT INTO devices (id, key_hash, apns_token, environment, created_at, updated_at, quiet_from, quiet_until, quiet_tz) VALUES ('n', 'hn', ?, 'production', ?, ?, 0, 1439, 'UTC')").run('n'.repeat(64), t, t)
  db.prepare("INSERT INTO follows (device_id, game_id, notify) VALUES ('n', 'dawnwalker', 'all')").run()
  const id = 'dawnwalker@1.1.1'
  const stored = db.prepare('SELECT notes FROM releases WHERE id = ?').get(id) as { notes: string }
  db.prepare("UPDATE releases SET notes = '[]' WHERE id = ?").run(id)
  db.prepare("UPDATE platform_releases SET pushed_at = NULL, alert_from = ? WHERE release_id = ? AND platform = 'ps5'").run(t, id)
  const first = preparePs5Push(db, id, { maxAgeHours: 72 })
  assert.equal((first.job!.payload as { notesPending?: boolean }).notesPending, true)
  // No notes yet: nothing to send, and nothing claimed.
  assert.equal(prepareNotesArrived(db, id, { maxAgeHours: 72 }).outcome.skipped, 'notLive')
  db.prepare('UPDATE releases SET notes = ? WHERE id = ?').run(stored.notes, id)
  const q = queueNewPs5(db, { maxAgeHours: 72 })
  const job = q.jobs.find((j) => j.job.releaseId === id && j.outcome.kind === 'notes-arrived')!.job
  const p = job.payload as { aps: { alert: { title: string; body: string }; sound?: string; 'interruption-level': string }; kind: string; digest?: unknown }
  const r = getRelease(db, id)!
  assert.deepEqual(p.aps.alert, notesAddedCopy(gameName(db, 'dawnwalker'), r.displayName))
  assert.equal(p.aps.alert.title, 'Notes added')
  assert.deepEqual([p.kind, p.digest, p.aps.sound, p.aps['interruption-level']], ['notes-arrived', undefined, 'default', 'active'])
  assert.equal(job.collapseId, `${id}#notes`)
  assert.equal(job.targets[0]!.quiet?.from, 0, 'quiet hours travel with the job, so delivery sends it passive inside them')
  assert.equal(prepareNotesArrived(db, id, { maxAgeHours: 72 }).outcome.skipped, 'alreadyPushed')
  assert.equal(queueNewPs5(db, { maxAgeHours: 72 }).jobs.filter((j) => j.job.releaseId === id).length, 0)
  // A release whose alert carried notes never gets a second one.
  db.prepare("UPDATE platform_releases SET pushed_at = NULL, notes_pending = 0, notes_pushed_at = NULL WHERE release_id = ? AND platform = 'ps5'").run(id)
  preparePs5Push(db, id, { maxAgeHours: 72 })
  assert.equal(prepareNotesArrived(db, id, { maxAgeHours: 72 }).outcome.skipped, 'notLive')
  // The collapse id keeps its suffix under APNs' 64-byte cap.
  const long = notesCollapseId('x'.repeat(80))
  assert.ok(long.endsWith('#notes') && Buffer.byteLength(long) === 64)
})

test('a Steam post whose own notes name PS5 as covered makes the PS5 row official; a list, a later date or a known issue does not', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260': steamNews([
      { gid: '11', title: 'Hotfix 1.3.1', date: recent(30), contents: '[list][*]Fixed a crash on PS5 when opening the map[*]Fixed a typo in the quest log[/list]', tags: ['patchnotes'] },
      { gid: '12', title: 'Hotfix 1.3.2', date: recent(20), contents: '[list][*]Fixed a crash on PC[*]Fixed a freeze on PS5 when joining co-op, which ships in a later build[/list] The PS5 version is coming soon after certification.', tags: ['patchnotes'] },
      { gid: '13', title: 'Hotfix 1.3.3', date: recent(10), contents: '[list][*]Cross-play between PC, PS5 and Xbox[*]Fixed a typo in the quest log[/list]', tags: ['patchnotes'] },
      { gid: '14', title: 'Hotfix 1.3.4', date: recent(5), contents: '[list][*]We are aware of an issue on PS5 and are working on it[*]Fixed a typo in the quest log[/list]', tags: ['patchnotes'] },
      { gid: '15', title: 'Hotfix 1.3.5', date: recent(4), contents: '[list][*]Fixed a crash on PC and Xbox[*]Fixed a PS5 crash that ships later today[/list]', tags: ['patchnotes'] },
    ]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  await runIngest(deps)
  const row = (id: string) => getRelease(db, id)?.platforms.find((p) => p.platform === 'ps5')
  const named = row('dawnwalker@1.3.1')!
  assert.deepEqual([named.status, named.verification, named.liveAt?.verification], ['live', 'official', 'official'])
  assert.equal(named.liveAt?.value, getRelease(db, 'dawnwalker@1.3.1')!.platforms.find((p) => p.platform === 'pc')!.liveAt?.value, 'dated the post, nothing back-dated')
  for (const id of ['dawnwalker@1.3.3', 'dawnwalker@1.3.4']) assert.equal(row(id)?.verification, 'assumed', `${id} stays assumed`)
  assert.notEqual(row('dawnwalker@1.3.2')?.verification, 'official', 'a PS5 fix with a later PS5 date stays unconfirmed')
  assert.notEqual(row('dawnwalker@1.3.5')?.verification, 'official', 'a PS5 line with "later" stays unconfirmed')
})

test('a PC size never lands on a PS5 row; a size written next to PS5 does, and a stored PC size is cleared on repair', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260': steamNews([
      { gid: '21', title: 'Hotfix 1.4.1', date: recent(30), contents: 'Download size: 6GB on PC. [list][*]Fixed a crash on PS5 when opening the map[/list]', tags: ['patchnotes'] },
      { gid: '22', title: 'Hotfix 1.4.2', date: recent(20), contents: '[list][*]Fixed a crash on PS5 when joining co-op[/list] PlayStation 5: 2.5 GB, PC: 6 GB', tags: ['patchnotes'] },
    ]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  await runIngest(deps)
  const row = (id: string) => getRelease(db, id)?.platforms.find((p) => p.platform === 'ps5')
  assert.equal(row('dawnwalker@1.4.1')?.verification, 'official')
  assert.equal(row('dawnwalker@1.4.1')?.sizeBytes ?? null, null, 'the PC download is not a PS5 size')
  assert.equal(row('dawnwalker@1.4.2')?.sizeBytes?.value, 2.5e9)
  // A size an older build stored from this PC source without naming PS5 is cleared; one written next to PS5 stays.
  store.upsertPlatform(db, 'dawnwalker@1.4.1', 'ps5', { status: 'live', verification: 'official', sizeBytes: store.field(6e9, 'official', 'dawnwalker-steam') })
  assert.equal(row('dawnwalker@1.4.1')?.sizeBytes?.value, 6e9)
  store.repairOwnPs5Size(db, 'dawnwalker@1.4.1', 'dawnwalker-steam', null, [6e9])
  assert.equal(row('dawnwalker@1.4.1')?.sizeBytes ?? null, null)
  store.repairOwnPs5Size(db, 'dawnwalker@1.4.2', 'other-source', null, [2.5e9])
  assert.equal(row('dawnwalker@1.4.2')?.sizeBytes?.value, 2.5e9, "another source's size stays")
  // A stored size that is another platform's in the same post (AC Shadows 1.1.12: Xbox 20.42 GB stored, PS5 2.3 GB) is replaced by the post's PS5 size.
  store.upsertPlatform(db, 'dawnwalker@1.4.2', 'ps5', { status: 'live', verification: 'official', sizeBytes: store.field(20.42e9, 'official', 'dawnwalker-steam'), confirm: true })
  store.repairOwnPs5Size(db, 'dawnwalker@1.4.2', 'dawnwalker-steam', store.field(2.3e9, 'official', 'dawnwalker-steam'), [20.42e9, 2.3e9])
  assert.equal(row('dawnwalker@1.4.2')?.sizeBytes?.value, 2.3e9)
  // A size that is not in this post at all (another post of the release) is left alone.
  store.repairOwnPs5Size(db, 'dawnwalker@1.4.2', 'dawnwalker-steam', null, [9e9])
  assert.equal(row('dawnwalker@1.4.2')?.sizeBytes?.value, 2.3e9)
})

test('repair: two posts of one release a minute apart across midnight share one assumed row, so the earlier post still repairs its stated time', async () => {
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({ 'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=3751260': steamNews([{ gid: '31', title: 'Hotfix 1.5.1', date: recent(30), contents: 'Small fixes.', tags: ['patchnotes'] }]) })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  await runIngest(deps)
  const id = 'dawnwalker@1.5.1'
  const row = () => getRelease(db, id)?.platforms.find((p) => p.platform === 'ps5')
  const early = '2026-09-21T23:59:30.000Z'
  // The second post, one minute later and on the next UTC day, wrote the assumed time.
  store.upsertPlatform(db, id, 'ps5', { status: 'live', verification: 'assumed', liveAt: store.field('2026-09-22T00:00:30.000Z', 'assumed', 'dawnwalker-steam'), confirm: true })
  // Both posts are seen for this release, so the lone-post allowance does not apply.
  db.prepare("INSERT OR IGNORE INTO seen_posts (source_id, post_id, release_id, seen_at) VALUES ('dawnwalker-steam', 'sibling-a', ?, ?), ('dawnwalker-steam', 'sibling-b', ?, ?)").run(id, early, id, early)
  const stated = '2026-09-23T08:00:00.000Z'
  store.repairOwnLiveAt(db, id, 'dawnwalker-steam', early, store.field(stated, 'assumed', 'dawnwalker-steam'), 'announced')
  assert.deepEqual([row()?.status, row()?.liveAt?.value], ['announced', stated])
})

test('bug-141: an assumed live PS5 row turns official when the update notes name PS5 as covered; platform lists, delays and PS4 updates stay assumed', async () => {
  const { db } = await setup()
  const t = new Date().toISOString()
  const note = (text: string) => JSON.stringify([{ title: 'Fixes', items: [{ text, ps5ProOnly: false, pcOnly: false, category: 'fixed' }] }])
  const add = (id: string, text: string, ps4 = 0) => {
    db.prepare(`INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at, ps4) VALUES (?, 'dawnwalker', ?, ?, 'patch', 'studio', ?, ?, '["dawnwalker-steam"]', 'x', ?, ?, ?)`).run(id, id, id, '2026-12-01T00:00:00.000Z', note(text), t, t, ps4)
    db.prepare(`INSERT INTO platform_releases (release_id, platform, status, verification, live_at, updated_at) VALUES (?, 'ps5', 'live', 'assumed', ?, ?)`).run(id, JSON.stringify({ value: '2026-12-01T00:00:00.000Z', verification: 'assumed', sourceId: 'dawnwalker-steam', checkedAt: t }), t)
  }
  add('dawnwalker@named', 'Fixed a crash that stopped PS5 players opening the map screen')
  add('dawnwalker@list', 'Cross-play between PC, PS5 and Xbox is now supported across every region')
  add('dawnwalker@later', 'Fixed a crash on the map screen. The PS5 version is coming later')
  add('dawnwalker@ps4', 'Fixed a crash that stopped PS5 players opening the map screen', 1)
  const n = store.promoteAssumedNamedOnPs5(db, ps5CoveredLine)
  const v = (id: string) => (db.prepare("SELECT verification, live_at FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(id) as { verification: string; live_at: string })
  assert.equal(n, 1)
  assert.equal(v('dawnwalker@named').verification, 'official')
  assert.equal(JSON.parse(v('dawnwalker@named').live_at).verification, 'official')
  for (const id of ['dawnwalker@list', 'dawnwalker@later', 'dawnwalker@ps4']) assert.equal(v(id).verification, 'assumed', id)
  assert.equal(store.promoteAssumedNamedOnPs5(db, ps5CoveredLine), 0)
})

test('bug-142: an assumed PS5 row whose update name is for the PC build is dropped; official rows and other names stay', async () => {
  const { db } = await setup()
  const t = new Date().toISOString()
  const add = (id: string, name: string, ver: 'assumed' | 'official') => {
    db.prepare(`INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at) VALUES (?, 'dawnwalker', ?, ?, 'patch', 'studio', '2026-12-01T00:00:00.000Z', '[]', '[]', 'x', ?, ?)`).run(id, id, name, t, t)
    db.prepare(`INSERT INTO platform_releases (release_id, platform, status, verification, updated_at) VALUES (?, 'ps5', 'live', ?, ?)`).run(id, ver, t)
  }
  add('dawnwalker@kit', 'Dawnwalker Game and Creator Kit Patch Notes - 1 Dec 2026', 'assumed')
  add('dawnwalker@kit-official', 'Dawnwalker Creator Kit Patch', 'official')
  add('dawnwalker@game', 'Update 2.0', 'assumed')
  const row = (id: string) => db.prepare("SELECT 1 FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(id)
  assert.equal(store.dropPcTitledAssumedPs5(db, pcTitledPost), 1)
  assert.equal(row('dawnwalker@kit'), undefined)
  assert.ok(row('dawnwalker@kit-official') && row('dawnwalker@game'))
  assert.equal(store.dropPcTitledAssumedPs5(db, pcTitledPost), 0)
})

// bug-169 (Terry, 17 Dec): a game whose notes no allowed source carries gets "<Game> <update> is out. Playscribe can't read this game's notes."
test('bug-169 alert: a notesGap game says it can\u2019t read the notes, never waits for a Notes added alert; every other game keeps the signed words', async () => {
  const { prepareNotesArrived, preparePs5Push } = await import('../src/push/notify.ts')
  const { registry } = await import('../src/registry.ts')
  // Copy: only a flagged game with no notes, and not a likely row.
  assert.deepEqual(alertCopy('Fortnite', false, 'Update 44.10', 'official', true), { title: 'New PS5 update', body: 'Fortnite Update 44.10 is out. Playscribe can\u2019t read this game\u2019s notes.' })
  assert.equal(alertCopy('Fortnite', false, 'Update 44.10', 'official', false).body, 'No patch notes found yet for Fortnite Update 44.10.', 'an unflagged game keeps the signed line')
  assert.equal(alertCopy('Fortnite', true, 'Update 44.10', 'official', true).body, 'Fortnite has a new PS5 update.', 'with notes it is the normal alert')
  assert.equal(alertCopy('Destiny 2', false, 'Update 9.7.0.6', 'pending', true).title, 'New update', 'a likely row keeps its likely words')
  // Terry, 17 Dec: "Patch notes linked." only when the update really links the studio's own page; a status page is not that.
  const { linksOfficialNotes } = await import('../src/push/notify.ts')
  assert.equal(alertCopy('Fortnite', false, 'Update 44.10', 'official', true, 'exact').body, 'Fortnite Update 44.10 is out. Patch notes linked.')
  assert.equal(alertCopy('Fortnite', false, 'Update 44.10', 'official', true, 'general').body, 'Fortnite Update 44.10 is out. Official page linked.')
  assert.equal(alertCopy('Fortnite', false, 'Update 44.10', 'official', false, 'exact').body, 'No patch notes found yet for Fortnite Update 44.10.', 'an unflagged game never says linked')
  assert.deepEqual([linksOfficialNotes({ ps5Page: 'https://www.bungie.net/7/en/News/Article/destiny_2_update_9_7_0_6' }), linksOfficialNotes({ ps5Page: 'https://status.epicgames.com/incidents/c3k5xm2ktddk' }), linksOfficialNotes({}), linksOfficialNotes(undefined), linksOfficialNotes({ ps5Page: 'not a url' })], [true, false, false, false, false])
  const longName = 'A'.repeat(100)
  assert.equal(alertCopy(longName, false, 'Update 1.0.4', 'official', true).body, `${longName} is out. Playscribe can\u2019t read this game\u2019s notes.`, 'a long name drops the update name, as the other alerts do')
  // Wiring: flag dawnwalker for the test, as the registry does for Fortnite.
  const { db } = await setup()
  const t = new Date().toISOString()
  db.prepare("INSERT INTO devices (id, key_hash, apns_token, environment, created_at, updated_at) VALUES ('u', 'hu', ?, 'production', ?, ?)").run('u'.repeat(64), t, t)
  db.prepare("INSERT INTO follows (device_id, game_id, notify) VALUES ('u', 'dawnwalker', 'all')").run()
  const id = 'dawnwalker@1.1.1'
  const stored = db.prepare('SELECT notes FROM releases WHERE id = ?').get(id) as { notes: string }
  db.prepare("UPDATE releases SET notes = '[]' WHERE id = ?").run(id)
  db.prepare("UPDATE platform_releases SET pushed_at = NULL, alert_from = ?, verification = 'official' WHERE release_id = ? AND platform = 'ps5'").run(t, id)
  const game = registry.games.dawnwalker!
  game.notesGap = { reason: 'test', next: 'test', since: '2026-12-17' }
  try {
    const job = preparePs5Push(db, id, { maxAgeHours: 72 }).job!
    const p = job.payload as { aps: { alert: { title: string; body: string } }; notesPending?: boolean; notesReadable?: boolean }
    assert.equal(p.aps.alert.title, 'New PS5 update')
    // The test release links its PS5 page, so the studio's own page is linked; with the link gone it says it can't read the notes.
    assert.ok(p.aps.alert.body.endsWith(' is out. Patch notes linked.'), p.aps.alert.body)
    db.prepare("UPDATE releases SET links = '{}' WHERE id = ?").run(id)
    db.prepare("UPDATE platform_releases SET pushed_at = NULL WHERE release_id = ? AND platform = 'ps5'").run(id)
    const bare = preparePs5Push(db, id, { maxAgeHours: 72 }).job!.payload as { aps: { alert: { body: string } } }
    assert.ok(bare.aps.alert.body.endsWith(' is out. Playscribe can\u2019t read this game\u2019s notes.'), bare.aps.alert.body)
    // A registry notesLink alone (no per-update link) is a general page: "Official page linked." (Terry, 17 Dec).
    // On since the app shows the row (#1038): the alert promises a link the player finds.
    game.notesLink = 'https://example.com/news'
    db.prepare("UPDATE platform_releases SET pushed_at = NULL WHERE release_id = ? AND platform = 'ps5'").run(id)
    const general = preparePs5Push(db, id, { maxAgeHours: 72 }).job!.payload as { aps: { alert: { body: string } } }
    assert.ok(general.aps.alert.body.endsWith(' is out. Official page linked.'), general.aps.alert.body)
    assert.deepEqual([p.notesPending, p.notesReadable], [undefined, false])
    assert.equal((db.prepare("SELECT notes_pending AS n FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(id) as { n: number }).n, 0, 'no Notes added alert will be waited for')
    db.prepare('UPDATE releases SET notes = ? WHERE id = ?').run(stored.notes, id)
    assert.equal(prepareNotesArrived(db, id, { maxAgeHours: 72 }).outcome.skipped, 'notLive', 'a flagged game never gets Notes added')
  } finally {
    delete game.notesGap
    delete game.notesLink
  }
})

// bug-216 (Jun, beta 8): a story that only mentions the game in passing is not news about it.
test('bug-216: a comparison or a person naming the game past the opening words is a passing mention; a headline that opens with the game is not', async () => {
  const { isPassingMention } = await import('../src/ingest/pipeline.ts')
  const g = { id: 'hades-2', name: 'Hades II' }
  assert.equal(isPassingMention(g, 'The animator of the prettiest roguelike I’ve seen since Hades 2 suddenly died during development'), true)
  assert.equal(isPassingMention(g, 'Ocarina of Time remake is a reminder that "not much does it better" than Zelda, Hades 2 lead says'), true)
  assert.equal(isPassingMention(g, 'Despite AI and layoffs, Hades 2 director is optimistic because people will always want great games'), true)
  assert.equal(isPassingMention({ id: 'stardew-valley', name: 'Stardew Valley' }, 'Fields of Mistria is still the best farming simulator since Stardew Valley'), true)
  assert.equal(isPassingMention({ id: 'minecraft', name: 'Minecraft' }, 'This 100-player medieval siege simulator that looks like Minecraft but plays like Chivalry 2'), true)
  assert.equal(isPassingMention(g, 'Hades II v1.0 Is Now Available!'), false)
  assert.equal(isPassingMention(g, 'Hades 2 director says the game will get a free update'), false)
  assert.equal(isPassingMention(g, 'Supergiant adds a new weapon aspect to Hades II in its latest patch'), false)
  assert.equal(isPassingMention({ id: 'hades', name: 'Hades' }, 'Hades & Hades II Gallery Exhibition!'), false)
})

// data-persona-games-sweep-08 (GT7, Marcus): a headline that names the game with a possessive still names it.
test('matchesGame: a possessive after the game name still matches, and a name with its own apostrophe still does', async () => {
  const { matchesGame } = await import('../src/ingest/pipeline.ts')
  assert.equal(matchesGame('Gran Turismo 7', "Gran Turismo 7's Free PS5 Update Adds Family Mode for Parents", { aliases: ['GT7'] }), true)
  assert.equal(matchesGame('Elden Ring', 'Elden Ring’s Free Update Out Now'), true)
  assert.equal(matchesGame("Assassin's Creed Valhalla", "Assassin's Creed Valhalla Update 1.8 is out"), true)
  assert.equal(matchesGame('Gran Turismo 7', "Gran Turismo Sport's Update", {}), false)
})

test('pressStatusOf: an article that gives the update a date still ahead is announced, not live', async () => {
  const { pressStatusOf } = await import('../src/ingest/pipeline.ts')
  assert.equal(pressStatusOf("Gran Turismo 7's Free PS5 Update Adds Family Mode for Parents", 'The next major update for Gran Turismo 7, due out on 10th December, will include tons of content.'), 'announced')
  assert.equal(pressStatusOf('Update 1.72 for Game on PS5', 'The update arrives on December 10 and adds cars.'), 'announced')
  assert.equal(pressStatusOf('Dawnwalker PS5 Patch 1.1 Out Now, 13GB Update', 'The patch is 12.882GB on PS5 and brings it to version 01.004.000.'), 'live')
})

test('pressStatusOf: a recap of a past date is not an announcement; a December article promising a January date is', async () => {
  const { pressStatusOf } = await import('../src/ingest/pipeline.ts')
  assert.equal(pressStatusOf('Game Update 1.2 on PS5', 'The update, which arrives on 3rd December, adds cars.', '2026-12-05T10:00:00.000Z'), 'live')
  assert.equal(pressStatusOf('Game Update 1.2 on PS5', 'The update arrives on 10th December and adds cars.', '2026-12-05T10:00:00.000Z'), 'announced')
  assert.equal(pressStatusOf('Game Update 1.2 on PS5', 'The update arrives on 14th January and adds cars.', '2026-12-05T10:00:00.000Z'), 'announced')
})

// data-persona-games-sweep-08 (GT7): the 5 Dec article was seen and dropped before the matching fix; a backfill reads it again.
test('a backfill reads again a press post that made no release; a normal run does not', async () => {
  const { runIngest, seedGames } = await import('../src/ingest/pipeline.ts')
  const day = (d: number) => new Date(Date.now() - d * 86400e3).toISOString()
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    'https://www.pushsquare.com/news/2026/12/gt7-family': pressArticle("Gran Turismo 7's Free PS5 Update Adds Family Mode", 'The next major update, due out on 10th December, adds cars.'),
    'https://www.pushsquare.com/tags/updates': pressIndexPage([{ title: "Gran Turismo 7's Free PS5 Update Adds Family Mode", path: 'news/2026/12/gt7-family', date: '2026-12-05T10:00:00.000Z', tags: ['PS5', 'Gran Turismo', 'Updates'] }]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  db.prepare("INSERT INTO seen_posts (source_id, post_id, release_id, seen_at) VALUES ('pushsquare', 'https://www.pushsquare.com/news/2026/12/gt7-family', NULL, ?)").run(day(1))
  await runIngest(deps)
  assert.equal((db.prepare("SELECT COUNT(*) AS n FROM releases WHERE game_id = 'gt7'").get() as { n: number }).n, 0, 'a normal run leaves a seen post alone')
  await runIngest(deps, { until: '2026-11-01T00:00:00.000Z', force: true })
  const row = db.prepare("SELECT p.status FROM releases r JOIN platform_releases p ON p.release_id = r.id AND p.platform = 'ps5' WHERE r.game_id = 'gt7'").get() as { status: string } | undefined
  // bug-317: the article gives the day (10 December), so the row keeps it: announced until that day is over, live after it.
  const due = Date.parse('2026-12-10T20:00:00.000Z')
  assert.equal(row?.status, Date.now() >= due ? 'live' : 'announced')
  const at = db.prepare("SELECT p.live_at FROM releases r JOIN platform_releases p ON p.release_id = r.id AND p.platform = 'ps5' WHERE r.game_id = 'gt7'").get() as { live_at: string }
  assert.equal(JSON.parse(at.live_at).value, '2026-12-10T20:00:00.000Z')
})

test('a crossover headline is the lead game\'s story, and "before a major update" is announced (Zenless Zone Zero and Honkai: Star Rail, 14 Dec)', async () => {
  const { isPassingMention, pressStatusOf } = await import('../src/ingest/pipeline.ts')
  const title = 'Honkai: Star Rail Fills Time Before Major PS5 Update with Zenless Zone Zero Crossover'
  assert.equal(isPassingMention({ id: 'zenless-zone-zero-200551', name: 'Zenless Zone Zero' }, title), true)
  assert.equal(isPassingMention({ id: 'honkai-star-rail', name: 'Honkai: Star Rail' }, title), false)
  assert.equal(isPassingMention({ id: 'zenless-zone-zero-200551', name: 'Zenless Zone Zero' }, 'Zenless Zone Zero Version 2.0 Update Is Live on PS5'), false)
  assert.equal(pressStatusOf(title, 'Both Ellen Joe and Astra Yao will headline v4.8, coming on 23rd December.'), 'announced')
  assert.equal(pressStatusOf('Fallout 76 Even Has Pets Now, Part of New PS5 Update', 'Live now on PS5 and PS4, the World Pets update is free'), 'live')
})

// data-persona-games-sweep-08 (14 Dec crossover): a row an old rule made for the wrong game goes in a backfill; the lead game keeps its own.
test('a backfill drops the press row of a game the headline only mentions in passing', async () => {
  const { runIngest, seedGames } = await import('../src/ingest/pipeline.ts')
  const store = await import('../src/store.ts')
  const day = (d: number) => new Date(Date.now() - d * 86400e3).toISOString()
  const at = day(11)
  const title = 'Dawnwalker Fills Time Before Major PS5 Update with Gran Turismo 7 Crossover'
  const url = 'https://www.pushsquare.com/news/2026/12/crossover'
  const db = openDb(':memory:')
  const fetchFn = fakeFetch({
    // A day still ahead whenever the test runs: once it has passed the row would rightly be live (bug-317).
    [url]: pressArticle(title, `Both cars will headline v4.8, coming on ${new Date(Date.now() + 5 * 86400e3).toLocaleDateString('en-GB', { day: 'numeric', month: 'long', timeZone: 'UTC' })}.`),
    'https://www.pushsquare.com/tags/updates': pressIndexPage([{ title, path: 'news/2026/12/crossover', date: at, tags: ['PS5', 'Updates'] }]),
  })
  const deps = { db, fetchFn, igdb: null }
  await seedGames(deps)
  const make = (gameId: string) => store.upsertRelease(db, { gameId, versionKey: `major-${at.slice(0, 10)}`, displayName: 'PS5 update', kind: 'silent', kindBasis: 'inferred', announcedAt: at, notes: [], sourceId: 'pushsquare', ps4: false })
  const wrong = make("gt7").id
  const lead = make('dawnwalker').id
  store.upsertPlatform(db, lead, 'ps5', { status: 'live', verification: 'reported', liveAt: store.field(at, 'reported', 'pushsquare') })
  db.prepare("INSERT INTO seen_posts (source_id, post_id, release_id, seen_at) VALUES ('pushsquare', ?, ?, ?)").run(url, wrong, day(10))
  await runIngest(deps, { until: '2026-11-01T00:00:00.000Z', force: true })
  const n = (g: string) => (db.prepare('SELECT COUNT(*) AS n FROM releases WHERE game_id = ?').get(g) as { n: number }).n
  assert.equal(n('gt7'), 0)
  assert.ok(n('dawnwalker') >= 1)
  assert.equal((db.prepare("SELECT status FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(lead) as { status: string }).status, 'announced', 'the lead game row is re-read: a preview is announced, not live')
})

test('a date-named press row with a noted release up to 3 days before it folds into that release (Fallout 76 World Pets, 1 and 2 Dec)', async () => {
  const db = openDb(':memory:')
  await seedGames({ db, fetchFn: fakeFetch({}), igdb: null })
  const day = (d: number) => new Date(Date.now() - d * 86400e3).toISOString()
  const studio = store.upsertRelease(db, { gameId: 'dawnwalker', versionKey: `post-${day(5).slice(0, 10)}`, displayName: 'World Pets', kind: 'major', kindBasis: 'inferred', announcedAt: day(5), notes: [{ title: 'Changes', items: ['Pets follow you.'] }] as any, sourceId: 'dawnwalker-steam', ps4: false }).id
  const press = store.upsertRelease(db, { gameId: 'dawnwalker', versionKey: `major-${day(4).slice(0, 10)}`, displayName: 'PS5 update', kind: 'silent', kindBasis: 'inferred', announcedAt: day(4), notes: [], sourceId: 'pushsquare', ps4: false }).id
  store.upsertPlatform(db, press, 'ps5', { status: 'live', verification: 'reported', liveAt: store.field(day(4), 'reported', 'pushsquare') })
  assert.equal(store.mergeSilentDuplicates(db), 1)
  const ids = (db.prepare("SELECT id FROM releases WHERE game_id = 'dawnwalker'").all() as { id: string }[]).map((r) => r.id)
  assert.deepEqual(ids, [studio])
  // an announced press row is not folded: it may be a different, later update
  const later = store.upsertRelease(db, { gameId: 'dawnwalker', versionKey: `major-${day(3).slice(0, 10)}`, displayName: 'PS5 update', kind: 'silent', kindBasis: 'inferred', announcedAt: day(3), notes: [], sourceId: 'pushsquare', ps4: false }).id
  store.upsertPlatform(db, later, 'ps5', { status: 'announced', verification: 'reported' })
  assert.equal(store.mergeSilentDuplicates(db), 0)
})

test('bug-225: the push digest says "unsorted" only for one untyped group, with the count of its lines', async () => {
  const { unsortedDigest } = await import('../src/push/notify.ts')
  const d = (n: number, f: number, b: number, o: number) => ({ new: n, fixed: f, balance: b, other: o, ps5: 0 })
  const g = (pcOnly = false) => ({ items: [{ pcOnly }] })
  assert.deepEqual(unsortedDigest({ notes: [g()], digest: d(0, 0, 0, 7) }), { unsorted: true, other: 7 })
  assert.deepEqual(unsortedDigest({ notes: [g(), g()], digest: d(0, 0, 0, 7) }), {}, 'two groups: sorted by the post')
  assert.deepEqual(unsortedDigest({ notes: [g()], digest: d(0, 3, 0, 4) }), {}, 'a line typed fixed: sorted')
  assert.deepEqual(unsortedDigest({ notes: [g(), g(true)], digest: d(0, 0, 0, 2) }), { unsorted: true, other: 2 }, 'a group of PC-only lines does not count')
  assert.deepEqual(unsortedDigest({ notes: [], digest: d(0, 0, 0, 0) }), {}, 'no notes: nothing to say')
})
