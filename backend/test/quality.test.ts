import assert from 'node:assert/strict'
import { mkdtempSync, readFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { test } from 'node:test'
import { openDb } from '../src/db.ts'
import { exportStatic } from '../src/export.ts'
import { failingSources, healthSummary } from '../src/health.ts'
import { runIngest, seedGames } from '../src/ingest/pipeline.ts'
import { coverageProblems, feedProblems, releaseProblems } from '../src/quality.ts'
import { extractNotes } from '../src/ingest/notes.ts'
import { onlyRemovesSpoilerFlags } from '../src/store.ts'
import { registry } from '../src/registry.ts'
import { fakeFetch } from './helpers.ts'

test('roadmap feed health: a source failing three polls in a row is reported, and a good poll clears it', async () => {
  const db = openDb(':memory:')
  const deps = { db, fetchFn: fakeFetch({ 'https://': { status: 500 } }), igdb: null }
  await seedGames(deps)
  for (let i = 0; i < 2; i++) await runIngest(deps, { force: true })
  assert.deepEqual(failingSources(db), [])
  await runIngest(deps, { force: true })
  const sick = failingSources(db)
  assert.ok(sick.length > 0 && sick.every((s) => s.failStreak >= 3))
  assert.match(healthSummary(sick), /failed 3 or more polls in a row/)
  assert.equal(healthSummary([]), '')
  db.prepare('UPDATE source_state SET fail_streak = 0').run()
  assert.deepEqual(failingSources(db), [])
})

test('data quality: no PC version shown as PS5, no source names in user-facing text', () => {
  const ok = { id: 'g@1', displayName: 'Update 1.1', platforms: [{ platform: 'ps5', version: { value: '1.1' } }, { platform: 'pc', version: { value: '1.2' } }], notes: [{ title: 'Fixes', items: [{ text: 'Fixed a crash' }] }] }
  assert.deepEqual(releaseProblems(ok), [])
  const same = { ...ok, platforms: [{ platform: 'ps5', version: { value: '1.2' } }, { platform: 'pc', version: { value: '1.2' } }] }
  assert.equal(releaseProblems(same).length, 1)
  const named = { ...ok, notes: [{ title: 'Fixes', items: [{ text: 'Via Push Square: fixed a crash' }] }] }
  assert.equal(releaseProblems(named).length, 1)
})

test('data quality: every indexed game has a release or an official link; link-only games are covered', async () => {
  assert.deepEqual(coverageProblems({ games: [{ id: 'nope', releaseCount: 0 }, { id: 'x', releaseCount: 2 }] }), ['nope: no release and no official site or patch-notes link'])
  for (const id of ['death-stranding-2', 'ff16', 'ff7-rebirth', 'ghost-of-tsushima', 'spider-man-2', 'stellar-blade', 'minecraft', 'rocket-league', 'valorant', 'fortnite', 'astro-bot', 'gt7', 'yotei', 'wolverine', 'alan-wake-2', 'genshin-impact']) {
    const l = registry.games[id]?.links
    assert.ok(l?.official?.startsWith('https://'), id)
    if (!['death-stranding-2', 'ff16', 'ff7-rebirth', 'ghost-of-tsushima', 'spider-man-2', 'stellar-blade'].includes(id)) assert.ok(l?.patchNotes?.startsWith('https://'), id)
  }
  const db = openDb(':memory:')
  const deps = { db, fetchFn: fakeFetch({}), igdb: null }
  await seedGames(deps)
  const out = mkdtempSync(`${tmpdir()}/q-`)
  exportStatic(db, out)
  assert.deepEqual(feedProblems(out), [])
})

test('0.2.0 contract: a feed exported with every release shape decodes; breaking values are caught', async () => {
  const { contractProblems: c } = await import('../src/contract.ts')
  const ok = { id: 'g@1', gameId: 'g', displayName: 'Update 1', kind: 'patch', kindBasis: 'inferred', announcedAt: '2026-10-22T09:17:48.000Z', notes: [{ title: 'Fixes', items: [{ text: 'x', ps5ProOnly: false, pcOnly: false, category: 'fixed', platforms: ['ps5'] }] }], sourceIds: ['s'], links: { steamNotes: 'https://store.steampowered.com/news/app/1' }, platforms: [{ platform: 'ps5', status: 'live', version: null, sizeBytes: { value: 100, verification: 'assumed', sourceId: 's', checkedAt: '2026-10-22T09:17:48.000Z' }, liveAt: null, bundles: [], verification: 'assumed', alert: { style: 'standard', from: '2026-10-22T09:17:48.000Z' } }] }
  assert.deepEqual(c.release(ok), [])
  assert.equal(c.release({ ...ok, kind: 'update' }).length, 1)
  assert.equal(c.release({ ...ok, notes: [{ title: 't', items: [{ text: 'x', platforms: ['ps4'] }] }] }).length, 1)
  assert.equal(c.release({ ...ok, links: { steamNotes: '' } }).length, 1)
  assert.equal(c.release({ ...ok, platforms: [{ ...ok.platforms[0], status: 'delayed' }] }).length, 1)
  assert.equal(c.latest({ updatedAt: null, releases: [] }).length, 1)
  assert.deepEqual(c.info({ games: { '1': { summary: 's', links: { official: 'https://a.example/x' }, similar: [{ igdbId: 2, name: 'n' }] } } }), [])
  assert.equal(c.info({ games: { '1': { links: { official: 'not a url' } } } }).length, 1)
})

test('0.2.0 contract: a malformed IGDB website URL (seen live in info/38) is caught', async () => {
  const { contractProblems: c, isUrl } = await import('../src/contract.ts')
  assert.ok(!isUrl('https://v.douyin.com/iDuoKPNm/ 8@4.com'))
  assert.ok(isUrl('https://www.minecraft.net/en-us'))
  assert.equal(c.info({ games: { '296238': { links: { official: 'https://v.douyin.com/iDuoKPNm/ 8@4.com' } } } }).length, 1)
})

test('notes never name a source: a quoting line is dropped, a heading becomes Changes, an emptied section goes', async () => {
  const { tagNotes } = await import('../src/ingest/notes.ts')
  const out = tagNotes([
    { title: 'Fixes', items: [{ text: 'Fixed a crash', pcOnly: false, category: 'fixed' }, { text: '"Best shooter of the year" - Gamespot', pcOnly: false, category: 'other' }] },
    { title: 'IGN review', items: [{ text: 'Added a lobby', pcOnly: false, category: 'new' }] },
    { title: 'Press', items: [{ text: 'Eurogamer says hello', pcOnly: false, category: 'other' }] },
  ] as any)
  assert.deepEqual(out.map((s) => [s.title, s.items.map((i) => i.text)]), [['Fixes', ['Fixed a crash']], ['Changes', ['Added a lobby']]])
  assert.deepEqual(releaseProblems({ id: 'x@1', displayName: 'Update 1', notes: out, platforms: [] }), [])
})

test('bug-123: a stored group labelled with a whole sentence is read as the post’s intro, not a group', async () => {
  const { tagNotes } = await import('../src/ingest/notes.ts')
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const sentence = 'Patch 1.17 has been released for ELDEN RING. This patch aims to bring support the Tarnished Pack DLC, scheduled for release on Friday, August 28, 2026.'
  const out = tagNotes([
    { title: sentence, items: [item('Please apply the latest update before playing.')] },
    { title: 'Tarnished Pack Additional Content', items: [item('Added a new weapon.')] },
  ])
  assert.deepEqual(out.map((s) => s.title), ['Changes', 'Tarnished Pack Additional Content'])
  assert.equal(out[0]!.items.length, 1)
  // A sentence that is a change itself, or one that is the only group, keeps its words as the first note.
  const only = tagNotes([{ title: 'Fixed a crash when loading a save that was made before the last patch.', items: [item('Also fixed a hang.')] }])
  assert.deepEqual(only.map((s) => s.title), ['Changes'])
  assert.equal(only[0]!.items[0]!.text, 'Fixed a crash when loading a save that was made before the last patch.')
  // A short label stays a label.
  assert.equal(tagNotes([{ title: 'Bug fixes', items: [item('Fixed a thing.')] }])[0]!.title, 'Bug fixes')
})

test('bug-123 follow-up: a leading sentence that is a notice to players stays as the first note', async () => {
  const { tagNotes } = await import('../src/ingest/notes.ts')
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  for (const t of ['Alert: Mods need to be updated for this version of the game, or they will not load.', 'NOTE: We are performing a Server Maintenance until August 3rd. Please read the details below.']) {
    const out = tagNotes([{ title: t, items: [item('Fixed a crash.')] }, { title: 'Fixes', items: [item('Fixed a hang.')] }])
    assert.deepEqual(out.map((s) => s.title), ['Changes', 'Fixes'])
    assert.equal(out[0]!.items[0]!.text, t)
  }
  const dropped = tagNotes([{ title: 'Join the Autopsy Simulator Discord server and get the news first!', items: [item('Fixed a crash.')] }, { title: 'Fixes', items: [item('Fixed a hang.')] }])
  assert.equal(dropped[0]!.items.length, 1)
})

test('bug-153: a lead-in group label and the post’s sign-off are not changes (EA Sports FC 27 1.3.1)', async () => {
  const { tagNotes } = await import('../src/ingest/notes.ts')
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const out = tagNotes([
    { title: 'Made the following changes', items: [item('Updated some commentary audio.')] },
    {
      title: 'Addressed the following issues',
      items: [
        item('Addressed various stability issues that could have occurred.'),
        item('Want to provide us direct feedback about EA SPORTS FC 27?'),
        item('and let us know what you think, it only takes a few minutes.'),
        item('Thanks to those who’ve provided and continue to provide feedback. Throughout the season we’ll provide more information.'),
        item('The EA SPORTS FC Team'),
      ],
    },
  ])
  assert.deepEqual(out.map((s) => [s.title, s.items.length]), [['Changes', 1], ['Fixes', 1]])
  // A thank-you in the middle, or one that carries news, stays; so does a label that names a platform.
  const keep = tagNotes([
    { title: 'Fixes', items: [item('Thanks to your feedback, here is a quick hotfix to solve the crash.'), item('Fixed a hang.')] },
    { title: 'The following changes apply to the PC version of the game', items: [item('Fixed a PC-only crash.')] },
  ])
  assert.equal(keep[0]!.items.length, 2)
  assert.equal(keep[1]!.title, 'The following changes apply to the PC version of the game')
})

test('bug-update-name-us-date-format: a date typed in an update name reads day month year, in whatever order the studio wrote it', async () => {
  const { dayMonthDates } = await import('../src/ingest/notes.ts')
  const at = (d: string) => `${d}T18:02:15.000Z`
  assert.equal(dayMonthDates('Apex Legends: Latest Update 11/25/2026', at('2026-11-25')), 'Apex Legends: Latest Update 25 Nov 2026')
  assert.equal(dayMonthDates('Apex Legends: Latest Update 11/4/26', at('2026-11-05')), 'Apex Legends: Latest Update 4 Nov 2026')
  assert.equal(dayMonthDates('Latest Apex Legends Update: 2025/10/09', at('2025-10-09')), 'Latest Apex Legends Update: 9 Oct 2025')
  assert.equal(dayMonthDates('Update 27.11.2024', at('2024-11-27')), 'Update 27 Nov 2024')
  assert.equal(dayMonthDates('Patch Notes for 08/15/24', at('2024-08-15')), 'Patch Notes for 15 Aug 2024')
  // Month and day could swap: the order that lands near the post wins.
  assert.equal(dayMonthDates('Hotfix 01/09/23', at('2023-09-01')), 'Hotfix 1 Sep 2023')
  assert.equal(dayMonthDates('Patch Notes - 09/12/23', at('2023-09-11')), 'Patch Notes - 12 Sep 2023')
  // Neither order lands near the post, or it is a version or a stat: left as written.
  assert.equal(dayMonthDates('Hotfix 1.20.2024', at('2024-01-20')), 'Hotfix 20 Jan 2024') // month.day.year, on the post's day
  assert.equal(dayMonthDates('Hotfix 1.20.2024', at('2024-06-20')), 'Hotfix 1.20.2024')
  assert.equal(dayMonthDates('Cooldown 30/28/26', at('2026-05-01')), 'Cooldown 30/28/26')
  assert.equal(dayMonthDates('Update 1.0.114', at('2026-05-01')), 'Update 1.0.114')
  // Calendar-style versions are not dates, and a letter after the digits means it is not one either.
  assert.equal(dayMonthDates('Update 2026.4.1', at('2026-12-01')), 'Update 2026.4.1')
  assert.equal(dayMonthDates('Hotfix 2026.3.1', at('2026-10-30')), 'Hotfix 2026.3.1')
  assert.equal(dayMonthDates('Patch 2022.2.8s', at('2022-02-08')), 'Patch 2022.2.8s')
  assert.equal(dayMonthDates('Update 2026.12.1', at('2026-12-01')), 'Update 1 Dec 2026')
  // Dotted dates come day.month or month.day: the order that lands on the post wins, else the text stays.
  assert.equal(dayMonthDates('Hotfix 07.09.2026', at('2026-07-09')), 'Hotfix 9 Jul 2026')
  assert.equal(dayMonthDates('Update 27.11.2024', at('2024-11-27')), 'Update 27 Nov 2024')
  assert.equal(dayMonthDates('Update 13.02.2025', at('2025-07-13')), 'Update 13.02.2025')
  assert.equal(dayMonthDates('Update 1.2.25', at('2025-02-01')), 'Update 1.2.25')
  assert.equal(dayMonthDates('Patch 03/04/2026', at('2025-01-01')), 'Patch 03/04/2026')
})

test('data quality: a registry game with no cover art fails with its name; index-only games and covered games pass (bug-psplus-games-missing-covers)', async () => {
  const { registryCoverProblems } = await import('../src/quality.ts')
  const cover = { imageId: 'co1', url: 'https://images.igdb.com/x.jpg' }
  const index = { games: [
    { id: 'dawnwalker', name: 'The Blood of Dawnwalker', cover },
    { id: 'minecraft', name: 'Minecraft', cover: null },
    { id: 'some-index-game-123', name: 'Index Only', cover: null },
  ] }
  assert.deepEqual(registryCoverProblems(index), ['Registry games with no cover art: Minecraft (minecraft)'])
  assert.deepEqual(registryCoverProblems({ games: index.games.filter((g) => g.cover) }), [])
})

test('bug-168: a title date one day off the post\'s UTC day is restated as that day; same day, other gaps and sentences stay', async () => {
  const { alignSkewedTitleDate: align } = await import('../src/ingest/notes.ts')
  const at = (d: string) => `${d}T04:42:46.000Z`
  assert.equal(align('Apex Legends: Latest Update 15 Dec 2026', at('2026-12-16')), 'Apex Legends: Latest Update 16 Dec 2026', 'the reported Apex case')
  assert.equal(align('DIGGERGUN Patch - 10th December, 2025', at('2025-12-11')), 'DIGGERGUN Patch - 11 Dec 2025', 'ordinal and long month')
  assert.equal(align('Patch Notes 14 Jul 2023', '2023-07-13T15:00:00Z'), 'Patch Notes 13 Jul 2023', 'the studio date one day AFTER the post moves when the post is late in the UTC day (Asia/Pacific)')
  assert.equal(align('Patch Notes 14 Jul 2023', '2023-07-13T10:00:00Z'), 'Patch Notes 14 Jul 2023', 'a title the day AFTER a morning-UTC post is no skew: untouched')
  assert.equal(align('Update 1.2, 15 Dec 2026', '2026-12-16T12:00:00Z'), 'Update 1.2, 15 Dec 2026', 'a title the day BEFORE a midday-UTC post is no skew: untouched')
  assert.equal(align('Apex Legends: Latest Update - 14 Dec 2026', at('2026-12-14')), 'Apex Legends: Latest Update - 14 Dec 2026', 'same day agrees: untouched')
  assert.equal(align('Patch, 20th February, 2022', at('2023-02-20')), 'Patch, 20th February, 2022', 'a year off is a typo, not skew: untouched')
  assert.equal(align('PC Patch Notes - 28 Nov 2023', at('2023-12-05')), 'PC Patch Notes - 28 Nov 2023', 'a week off: untouched')
  assert.equal(align('New Hotfix Patch Notes | 23 Apr 2024', at('2024-04-24')), 'New Hotfix Patch Notes | 24 Apr 2024', 'the separator stays')
  assert.equal(align('Social Media Update - W/B 17 Mar 2025', at('2025-03-18')), 'Social Media Update - W/B 17 Mar 2025', 'a week-beginning date is meaning, not a label')
  assert.equal(align('A minor update from 29 Jan, 2022', at('2022-01-30')), 'A minor update from 29 Jan, 2022', 'a date a sentence needs stays')
  assert.equal(align('15 Dec 2026 Hotfix', at('2026-12-16')), '15 Dec 2026 Hotfix', 'a leading date is not touched')
  assert.equal(align('15 Dec 2026', at('2026-12-16')), '15 Dec 2026', 'no label to keep: untouched')
  assert.equal(align('Update 1.2 15 Dec 2026', null), 'Update 1.2 15 Dec 2026', 'no post date')
  // Month-end and year-end skews roll over correctly.
  assert.equal(align('Hotfix 31 Dec 2025', at('2026-01-01')), 'Hotfix 1 Jan 2026')
})

test('bug-170: a popular-list game the feed onboarded (not hand-registered) with no release yet passes the coverage guard', () => {
  const ids = JSON.parse(readFileSync(new URL('../scripts/ps5-coverage-top300.json', import.meta.url), 'utf8')).ids as number[]
  assert.deepEqual(coverageProblems({ games: [{ id: 'auto-popular', igdbId: ids[0], releaseCount: 0 }] }), [])
  assert.deepEqual(coverageProblems({ games: [{ id: 'auto-obscure', igdbId: 1, releaseCount: 0 }] }), ['auto-obscure: no release and no official site or patch-notes link'])
})

test('bug-212: a PS Plus lineup game the feed registered (plusLineup) with no release yet passes the coverage guard; the same entry without the mark does not', () => {
  assert.deepEqual(coverageProblems({ games: [{ id: 'lineup', igdbId: 1, releaseCount: 0, plusLineup: true }] }), [])
  assert.deepEqual(coverageProblems({ games: [{ id: 'lineup', igdbId: 1, releaseCount: 0 }] }), ['lineup: no release and no official site or patch-notes link'])
})

test('bug-188 (R-5): technical lines never blur, a long [spoiler] box stops blurring as a whole, named lines still blur', () => {
  const flagged = (body: string) => extractNotes(body).flatMap((s) => s.items.filter((i) => i.spoiler).map((i) => i.text))
  // B: after a definite warning, a heading-style, platform-prefixed or fault-only line is visible; a fix that names a quest or the end of the game is not.
  const warn = '## Changes\nWarning: the following notes contain spoilers.\n- Performance & Stability\n- PC: Addressed various issues with the Benchmark tool.\n- Fixed hardlock when opening a locked door.\n- Misc. typo and text format fixes.\n- Addressed various issues that prevented quests from completing, including Home Sweet Home.\n- Fixed a soft lock in the final combat in the game.\n- Improved the hint for the puzzle in \u201CBon Voyage\u201D.\n- Fixed the controller vibrating in the Oldest House Fault.'
  assert.deepEqual(flagged(warn), [
    'Addressed various issues that prevented quests from completing, including Home Sweet Home.',
    'Fixed a soft lock in the final combat in the game.',
    'Improved the hint for the puzzle in \u201CBon Voyage\u201D.',
    'Fixed the controller vibrating in the Oldest House Fault.',
  ])
  // A: a span of more than 5 lines is a collapse box; its plain lines show, its story, quoted and named lines still blur.
  const box = '## Changes\n[spoiler]\n- Fixed a bug with the shield.\n- Increased damage required to break Weak Spot.\n- Fixed the boss dying twice.\n- Fixed the \u201CBon Voyage\u201D door.\n- Elite Grenadier now reloads faster.\n- Reduced fuel use.\n[/spoiler]'
  assert.deepEqual(flagged(box), ['Increased damage required to break Weak Spot.', 'Fixed the boss dying twice.', 'Fixed the \u201CBon Voyage\u201D door.', 'Elite Grenadier now reloads faster.'])
  // A short span (5 lines or fewer) is a real spoiler: nothing unblurred except a technical line.
  assert.equal(flagged('## Changes\n[spoiler]\n- Fixed a bug with the shield.\n- Reduced fuel use.\n[/spoiler]').length, 2)
})

test('bug-188: a re-read that only removes spoiler flags replaces the stored notes; one that changes a word does not', () => {
  const it = (text: string, spoiler?: boolean) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const, ...(spoiler ? { spoiler } : {}) })
  const old = [{ title: 'Changes', items: [it('Fixed hardlock', true), it('Fixed the boss', true)] }]
  assert.equal(onlyRemovesSpoilerFlags(old, [{ title: 'Changes', items: [it('Fixed hardlock'), it('Fixed the boss', true)] }]), true)
  assert.equal(onlyRemovesSpoilerFlags(old, [{ title: 'Changes', items: [it('Fixed a hardlock'), it('Fixed the boss', true)] }]), false)
  assert.equal(onlyRemovesSpoilerFlags(old, old), false)
})
