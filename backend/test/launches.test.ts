import { test } from 'node:test'
import assert from 'node:assert/strict'
import { contentLaunchesOf, gameNamesOf, launchKind, launchOfOtherGame, namesOtherGame } from '../src/launches.ts'
import { launchProblems } from '../src/quality.ts'

const off = (title: string, date: string) => ({ title, date: `${date}T00:00:00Z`, verification: 'official' })
const T = '2026-12-29'

test('mf-01: an official "out now" expansion headline is a launch, named without its tail', () => {
  const l = contentLaunchesOf('palia', 'Palia', [off('The Royal Highlands Expansion is Now Available', '2026-05-12')], T)
  assert.deepEqual(l, [{ id: 'palia@2026-05-12', name: 'The Royal Highlands Expansion', kind: 'expansion', date: '2026-05-12' }])
})

test('mf-01: a named add-on headed by the game name counts without a content word (Silksong, Sea of Sorrow)', () => {
  const l = contentLaunchesOf('silksong', 'Hollow Knight: Silksong', [off('Hollow Knight: Silksong - Sea of Sorrow, Available Now!', '2026-12-11')], T)
  assert.equal(l.length, 1)
  assert.equal(l[0]!.name, 'Sea of Sorrow')
  assert.equal(l[0]!.id, 'silksong@2026-12-11')
})

test('mf-01: announcements, pre-orders, sales, patches and press headlines are not launches', () => {
  const news = [
    off('Hollow Knight: Silksong - Sea of Sorrow, free for all players December 11!', '2026-11-27'),
    off('Dark Arisen Expansion DLC pre-orders now live on Steam!', '2026-06-26'),
    off('Expansion Out Now Sale: 50% off', '2026-06-01'),
    off('Patch Version 1.1.33502 Now Live', '2026-12-23'),
    off('Hollow Knight: Silksong - Patch 1.2 Available Now', '2026-12-23'),
    { title: 'The Big Expansion Out Now', date: '2026-12-01T00:00:00Z', verification: 'reported' },
    off('Future Expansion Out Now', '2027-02-01'),
  ]
  assert.deepEqual(contentLaunchesOf('silksong', 'Hollow Knight: Silksong', news, T), [])
})

test('mf-01: newest first, at most 5, one per name, none older than two years', () => {
  const news = [
    off('Alpha Expansion Out Now', '2026-01-01'), off('Beta Expansion Out Now', '2026-02-01'), off('Gamma DLC Out Now', '2026-03-01'),
    off('Delta DLC Out Now', '2026-04-01'), off('Eps DLC Out Now', '2026-05-01'), off('Zeta DLC Out Now', '2026-06-01'),
    off('Zeta DLC Out Now', '2026-06-03'), off('Old Expansion Out Now', '2024-01-01'),
  ]
  const l = contentLaunchesOf('g', 'G', news, T)
  assert.deepEqual(l.map((x) => x.date), ['2026-06-01', '2026-05-01', '2026-04-01', '2026-03-01', '2026-02-01'])
  assert.equal(l.every((x) => ['expansion', 'dlc', 'free-update'].includes(x.kind)), true)
})

test('mf-01: kind is one of three values', () => {
  assert.equal(launchKind('Free content update out now'), 'free-update')
  assert.equal(launchKind('Pets & Dungeons DLC'), 'dlc')
})

const KNOWN = gameNamesOf([
  'Little Nightmares II', 'Little Nightmares III', 'Elden Ring', 'Elden Ring Nightreign', 'Hollow Knight', 'Hollow Knight: Silksong', 'Monster Hunter: World', 'Monster Hunter Wilds',
  'The Witcher 3: Wild Hunt', 'The Witcher 3: Wild Hunt Remastered', 'Hades', 'Hades II', 'Control', 'Control Resonant', 'The Alters', 'The Crew 2', 'The Crew Motorfest', 'Final Fantasy XIV Online', 'Final Fantasy XVI', 'Path of Exile', 'Path of Exile 2',
])

test('bug-297: a DLC for another game of the series is not this game\'s launch, known to us or not', () => {
  const backstage = off('The Backstage, the first DLC for Little Nightmares III is out now.', '2026-06-12')
  assert.deepEqual(contentLaunchesOf('ln2', 'Little Nightmares II', [backstage], T, KNOWN), [])
  assert.deepEqual(contentLaunchesOf('ln2', 'Little Nightmares II', [backstage], T), [], 'the number alone is enough')
  assert.deepEqual(contentLaunchesOf('ln1', 'Little Nightmares', [backstage], T), [], 'an unnumbered first game too')
  assert.equal(contentLaunchesOf('ln3', 'Little Nightmares III', [backstage], T, KNOWN).length, 1, 'the game it is for keeps it')
  // The headline has no content word: "Silksong - Sea of Sorrow" must not become a Hollow Knight add-on.
  const sorrow = off('Hollow Knight: Silksong - Sea of Sorrow, Available Now!', '2026-12-11')
  assert.deepEqual(contentLaunchesOf('hk', 'Hollow Knight', [sorrow], T, KNOWN), [])
  assert.equal(contentLaunchesOf('silksong', 'Hollow Knight: Silksong', [sorrow], T, KNOWN).length, 1)
})

test('bug-297: which headlines name another game of the series', () => {
  const other: [string, string][] = [
    ['Elden Ring', 'ELDEN RING NIGHTREIGN - The Forsaken Hollows DLC out now'], ['Monster Hunter: World', 'Monster Hunter Wilds expansion out now'], ['Hades', 'Hades 2 expansion is out now'],
    ['Hades II', 'New DLC for Hades out now'], ['Path of Exile 2', 'Path of Exile: Mirage expansion out now'], ['EA Sports FC 26', 'EA SPORTS FC™ 27 DLC out now'], ['NBA 2K26', 'NBA 2K27 DLC out now'],
    ['The Witcher 3: Wild Hunt', 'The Witcher IV expansion out now'], ['The Crew 2', 'The Crew Motorfest expansion out now'],
  ]
  for (const [game, title] of other) assert.equal(namesOtherGame(game, title, KNOWN), true, `${title} is not ${game}`)
  const own: [string, string][] = [
    ['Little Nightmares II', 'Little Nightmares 2 DLC out now'], ['Little Nightmares II', 'New DLC for Little Nightmares II and Little Nightmares III out now'], ['Elden Ring', 'ELDEN RING - Tarnished Pack DLC is out now'],
    ['The Witcher 3: Wild Hunt Remastered', 'The Witcher 3: Wild Hunt expansion out now'], ['Final Fantasy XIV Online', 'FINAL FANTASY XIV x FINAL FANTASY XVI DLC out now'],
    ['Path of Exile 2', 'Our Biggest Expansion is out now'], ['Control Resonant', 'Take Control: DLC out now'], ['Palia', 'Palia 1.0 expansion out now'], ['Palia', 'Palia x Hades II: free update out now'], ['Palia', 'Palia - 2 new DLCs out now'],
    ['Destiny 2', 'This Week in Destiny – 04/09/2026: expansion out now'], ['The Alters', 'The Crew 2 expansion out now'],
  ]
  for (const [game, title] of own) assert.equal(namesOtherGame(game, title, KNOWN), false, `${title} may be ${game}`)
})

test('bug-297: the feed check fails on a published launch that names another game of the series', () => {
  const file = (name: string, launch: string) => ({ game: { id: 'g', name }, contentLaunches: [{ name: launch }] })
  assert.deepEqual(launchProblems([file('Little Nightmares II', 'The Backstage, the first DLC for Little Nightmares III')], KNOWN), ['g: content launch "The Backstage, the first DLC for Little Nightmares III" names another game'])
  assert.equal(launchProblems([file('Hollow Knight', 'Silksong - Sea of Sorrow')], KNOWN).length, 1)
  assert.deepEqual(launchProblems([file('Little Nightmares III', 'The Backstage, the first DLC for Little Nightmares III'), file('Hollow Knight: Silksong', 'Sea of Sorrow'), file('Elden Ring', 'ELDEN RING - Tarnished Pack DLC')], KNOWN), [])
  assert.equal(launchOfOtherGame('Elden Ring', 'Nightreign - The Forsaken Hollows', KNOWN), true)
})
