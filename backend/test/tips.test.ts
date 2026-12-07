import assert from 'node:assert/strict'
import { test } from 'node:test'
import { checkTips, tipShows, type TipFile } from '../src/tips.ts'

const releases = [
  {
    id: 'g@1', kindBasis: 'studio', platforms: [{ platform: 'pc', status: 'live' }, { platform: 'ps5', status: 'live', verification: 'official' }],
    notes: [{ title: 'Changes', items: [
      { text: 'Added a new side quest, Clampdown, set in Night City.' },
      { text: 'Added support for DLSS 4.5 on PC.', pcOnly: true },
      { text: 'Fixed some minor issues.' },
      { text: 'Fixed some minor issues.' },
    ] }],
  },
  { id: 'g@2', kindBasis: 'inferred', platforms: [{ platform: 'ps5', status: 'live' }], notes: [{ title: 'Changes', items: [{ text: 'Photo mode has been added.' }] }] },
]
type T = TipFile['tips'][number]
const tip = (over: Partial<T>): T => ({ release: 'g@1', line: 'Added a new side quest, Clampdown', ps5Row: 'official', text: 'Clampdown is a new side quest.', ...over })
const run = (...tips: T[]) => checkTips({ game: 'g', tips }, releases)

test('tips: a tip that cites a real official line passes', () => {
  assert.deepEqual(run(tip({})), [])
})

test('tips: no release id fails (Nadia 27 Nov: no tip without one)', () => {
  assert.match(run(tip({ release: '' }))[0] ?? '', /no release id/)
  assert.match(run(tip({ release: undefined as unknown as string }))[0] ?? '', /no release id/)
})

test('tips: a release that is not in the feed, or is not official, fails', () => {
  assert.match(run(tip({ release: 'g@9' }))[0] ?? '', /not in the feed/)
  assert.match(run(tip({ release: 'g@2', line: 'Photo mode has been added.' }))[0] ?? '', /not an official/)
})

test('tips: the cited line must exist exactly once', () => {
  assert.match(run(tip({ line: 'Added a brand new thing' }))[0] ?? '', /matches 0 lines/)
  assert.match(run(tip({ line: 'Fixed some minor issues.' }))[0] ?? '', /matches 2 lines/)
})

test('tips: a tip from a PC-only line fails (the feed flag decides)', () => {
  assert.match(run(tip({ line: 'Added support for DLSS 4.5 on PC.', text: 'DLSS 4.5 is supported.' }))[0] ?? '', /PC-only/)
})

test('tips: one tip cites one line, so the same line twice fails; promises and "we" fail', () => {
  assert.match(run(tip({}), tip({ text: 'Another word for the same line.' })).join('|'), /cited twice/)
  assert.match(run(tip({ text: 'We will add more Clampdown soon.' }))[0] ?? '', /promise/)
  assert.match(run(tip({ text: 'x'.repeat(161) }))[0] ?? '', /over 160/)
})

test('tips: every named thing must be in the cited release, and a condition may not be dropped (Ezra 7 Dec)', () => {
  const r = [{ id: 'g@1', kindBasis: 'studio', platforms: [{ platform: 'ps5', status: 'live' }], notes: [{ title: 'Pack', items: [{ text: 'Added the Idus Knight class, which unlocks after you finish Gate Quest.' }] }] }]
  const base = { release: 'g@1', line: 'Added the Idus Knight class', ps5Row: 'assumed' as const }
  assert.deepEqual(checkTips({ game: 'g', tips: [{ ...base, text: 'The Idus Knight class unlocks after you finish Gate Quest.' }] }, r), [])
  assert.match(checkTips({ game: 'g', tips: [{ ...base, text: 'The Idus Knight class is added in the Tarnished Pack.' }] }, r).join('|'), /"Tarnished" is not in the text/)
  assert.match(checkTips({ game: 'g', tips: [{ ...base, text: 'The Idus Knight class is added.' }] }, r).join('|'), /condition \(after\)/)
  assert.deepEqual(checkTips({ game: 'g', tips: [{ ...base, text: 'The Idus Knight class is added.', condition: 'the unlock is not shown here' }] }, r), [])
})

test('tips: a release with no live PS5 row gets no tip (PC-only releases)', () => {
  const pc = [{ id: 'g@1', kindBasis: 'studio', platforms: [{ platform: 'pc', status: 'live' }], notes: [{ title: 'Changes', items: [{ text: 'Added a new side quest, Clampdown, set in Night City.' }] }] }]
  assert.match(checkTips({ game: 'g', tips: [{ release: 'g@1', line: 'Added a new side quest, Clampdown', ps5Row: 'assumed', text: 'Clampdown is a new side quest.' }] }, pc).join('|'), /no live PS5 row/)
})

test('tips: the stored PS5 row state must match the feed, and only official or reported rows show (Nadia 7 Dec)', () => {
  assert.match(run(tip({ ps5Row: 'assumed' }))[0] ?? '', /ps5Row is assumed but the release's PS5 row is official/)
  assert.equal(tipShows({ ps5Row: 'official' }), true)
  assert.equal(tipShows({ ps5Row: 'reported' }), true)
  assert.equal(tipShows({ ps5Row: 'assumed' }), false)
  assert.equal(tipShows({ ps5Row: 'pending' }), false)
  assert.equal(tipShows({}), false)
})
