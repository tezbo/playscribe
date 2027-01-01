import assert from 'node:assert/strict'
import { test } from 'node:test'
import { isOtherPlatform, namedVideos, readVideoTitles, shortVideoName } from '../src/videoTitles.ts'

// bug-319. Titles and channels as YouTube gave them on 2 Jan 2027.
const SILKSONG = new Map([
  ['pFAknD_9U7c', { title: 'Hollow Knight: Silksong Reveal Trailer', channel: 'Team Cherry' }],
  ['JSfuFlhsxZY', { title: 'Hollow Knight: Silksong - Xbox Game Pass Reveal Trailer - Xbox & Bethesda Games Showcase 2022', channel: 'XBOX' }],
  ['6XGeJwsUP9c', { title: 'Hollow Knight: Silksong - Release Trailer', channel: 'Team Cherry' }],
])

test('bug-319: Silksong: the Xbox trailer leaves and the other "Trailer" gets its name', () => {
  const videos = [{ youtubeId: 'pFAknD_9U7c', name: 'Hollow Knight: Silksong Reveal Trailer' }, { youtubeId: 'JSfuFlhsxZY', name: 'Trailer' }, { youtubeId: '6XGeJwsUP9c', name: 'Trailer' }]
  assert.deepEqual(namedVideos(videos, 'Hollow Knight: Silksong', SILKSONG), [{ youtubeId: 'pFAknD_9U7c', name: 'Hollow Knight: Silksong Reveal Trailer' }, { youtubeId: '6XGeJwsUP9c', name: 'Release Trailer' }])
})

test('bug-319: a game is never left without a video, and an unread title changes nothing', () => {
  const only = [{ youtubeId: 'JSfuFlhsxZY', name: 'Trailer' }]
  assert.deepEqual(namedVideos(only, 'Hollow Knight: Silksong', SILKSONG), only)
  assert.deepEqual(namedVideos(only, 'Hollow Knight: Silksong', new Map()), only)
})

test('bug-319: a publisher whose own channel is a console maker keeps three videos, last (Forza Horizon 5)', () => {
  const ids = ['a', 'b', 'c', 'd', 'e']
  const titles = new Map(ids.map((i) => [i, { title: i === 'd' ? 'Forza Horizon 5 Official Announce Trailer' : i === 'a' ? 'Forza Horizon 5 on Xbox Game Pass' : `Forza Horizon 5 ${i} Gameplay Trailer`, channel: i === 'e' ? 'Forza' : 'XBOX' }]))
  const out = namedVideos(ids.map((youtubeId) => ({ youtubeId, name: 'Trailer' })), 'Forza Horizon 5', titles)
  assert.deepEqual(out.map((v) => v.youtubeId), ['e', 'b', 'c'])
})

test('bug-319: the short name leaves out the game, the event, the platform and any site', () => {
  const cases: [string, string, string | null][] = [
    ['Split Fiction - Story Trailer | PS5 Games', 'Split Fiction', 'Story Trailer'],
    ['Diablo IV | Rogue Trailer', 'Diablo IV', 'Rogue Trailer'],
    ['Ghost of Yōtei - "Song of Vengeance" Trailer | PS5 Games', 'Ghost of Yōtei', 'Song of Vengeance Trailer'],
    ['SILENT HILL 2 Teaser Trailer (4K: EN) | KONAMI', 'Silent Hill 2', 'Teaser Trailer'],
    ['Horizon Zero Dawn - E3 2016 Trailer I PS4', 'Horizon Zero Dawn', 'E3 Trailer'],
    ['Tanuki: Pon\'s Summer — IGN Live Official Trailer', "Tanuki: Pon's Summer", null],
    ['Destiny 2 – Official “What is Destiny 2?” Trailer', 'Destiny 2', null],
    ['RV There Yet? Announcement Trailer', 'RV There Yet?', 'Announcement Trailer'],
    ['CRSED: F.O.A.D. Trailer', 'CRSED: F.O.A.D.', null],
    ['Dispatch Reveal Trailer The Game Awards 2024', 'Dispatch', 'Reveal Trailer'],
    ['Ace Combat 8: Wings of Theve World Premiere Trailer from The Game Awards 2025', 'Ace Combat 8: Wings of Theve', 'World Premiere Trailer'],
    ["PLAYERUNKNOWN'S BATTLEGROUNDS - The Game Awards 2017 Gameplay Trailer", 'PUBG: Battlegrounds', 'Gameplay Trailer'],
    ['Bye Sweet Carole - The featured trailer', 'Bye Sweet Carole', null],
    ['The Fate of Eorzea -- FINAL FANTASY XIV Trailer', 'Final Fantasy XIV Online', null],
    ['Stellar Blade (previously Project EVE) - State of Play Sep 2022 Story Trailer', 'Stellar Blade', 'State of Play Story Trailer'],
    ['Path of Exile 2 Official Trailer', 'Path of Exile 2', null],
    ['ELDEN RING ストーリートレーラー 【2021 The Game Awards】', 'Elden Ring', null],
  ]
  for (const [title, game, want] of cases) assert.equal(shortVideoName(title, game), want, title)
})

test('bug-319: another platform is told by the channel, or by a title that names one and not PlayStation', () => {
  assert.equal(isOtherPlatform({ title: 'Sea of Thieves #BeMorePirate Trailer', channel: 'XBOX' }), true)
  assert.equal(isOtherPlatform({ title: 'Stumble Guys Steam Launch Trailer', channel: 'Stumble Guys' }), true)
  assert.equal(isOtherPlatform({ title: 'DDS2 | Release Date Trailer for PS5 and Xbox Series X|S', channel: 'Movie Games' }), false)
  assert.equal(isOtherPlatform({ title: 'Lies of P - Story Trailer', channel: 'Lies of P' }), false)
})

test('bug-319: a title that fails to load is left out, the rest are read', async () => {
  const fetchFn = (async (url: string) => (String(url).includes('bad') ? new Response('', { status: 404 }) : Response.json({ title: 'A - Story Trailer', author_name: 'A' }))) as typeof fetch
  assert.deepEqual([...(await readVideoTitles(['ok', 'bad', 'ok'], fetchFn, 'test')).keys()], ['ok'])
})
