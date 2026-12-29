import { test } from 'node:test'
import assert from 'node:assert/strict'
import { contentLaunchesOf, launchKind } from '../src/launches.ts'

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
