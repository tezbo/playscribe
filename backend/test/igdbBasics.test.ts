import assert from 'node:assert/strict'
import { test } from 'node:test'
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { basicsOf, dropFaultyTimes, timeProblems, timeToBeatOf } from '../src/igdbBasics.ts'

test('basicsOf keeps IGDB names as stored, de-duplicated, and leaves absent values absent', () => {
  const b = basicsOf({ game_modes: [{ name: 'Single player' }, { name: 'Co-operative' }], themes: [{ name: 'Fantasy' }, { name: 'Fantasy' }], franchises: [{ name: 'The Witcher' }], collections: [{ name: 'The Witcher' }, { name: 'Open world RPGs' }] }, { hastily: 90000, normally: 180000, completely: 360000 })
  assert.deepEqual(b.modes, ['Single player', 'Co-operative'])
  assert.deepEqual(b.themes, ['Fantasy'])
  assert.deepEqual(b.franchises, ['The Witcher', 'Open world RPGs'])
  assert.deepEqual(b.timeToBeat, { hastily: 25, normally: 50, completely: 100 })
  assert.deepEqual(basicsOf({}, undefined), { modes: undefined, themes: undefined, franchises: undefined, timeToBeat: undefined })
})

test('timeToBeatOf: tenths of an hour, nothing under half an hour, no row no time', () => {
  assert.deepEqual(timeToBeatOf({ normally: 20520 }), { normally: 5.7 })
  assert.equal(timeToBeatOf({ hastily: 600 }), undefined)
  assert.equal(timeToBeatOf(undefined), undefined)
})

test('bug-300: times that contradict each other give none, never a partial set', () => {
  const h = 3600
  // Fortnite's own row: about 298 hours, "rushed" 3,839, everything 12,524.
  assert.equal(timeToBeatOf({ hastily: 3839 * h, normally: 298 * h, completely: 12524 * h }), undefined)
  assert.equal(timeToBeatOf({ hastily: 10 * h, normally: 29 * h, completely: 23 * h }), undefined)
  assert.equal(timeToBeatOf({ normally: 10 * h, completely: 7 * h }), undefined, 'two times are compared too')
  assert.equal(timeToBeatOf({ hastily: 10 * h, completely: 7 * h }), undefined, 'also with the normal run missing')
  assert.deepEqual(timeToBeatOf({ hastily: 90 * h, normally: 90 * h, completely: 90 * h }), { hastily: 90, normally: 90, completely: 90 }, 'equal times are in order')
  assert.deepEqual(timeToBeatOf({ completely: 7 * h }), { completely: 7 })
})

test('bug-300: published shards lose contradictory times and nothing else, and the feed check finds any left', () => {
  const root = mkdtempSync(join(tmpdir(), 'info-'))
  mkdirSync(join(root, 'info'))
  const good = JSON.stringify({ games: { 2: { timeToBeat: { hastily: 1, normally: 2, completely: 3 } } } }) + '\n'
  writeFileSync(join(root, 'info', '1.json'), JSON.stringify({ games: { 1: { summary: 'S', modes: ['Co-op'], timeToBeat: { hastily: 3839, normally: 298 } }, 3: { timeToBeat: { normally: 5 } } } }) + '\n')
  writeFileSync(join(root, 'info', '2.json'), good)
  writeFileSync(join(root, 'info', 'fetched-at'), '2026-12-30T00:00:00Z')
  assert.deepEqual(timeProblems(root), ['info 1: times to beat are out of order'])
  assert.equal(dropFaultyTimes(root), 1)
  assert.deepEqual(JSON.parse(readFileSync(join(root, 'info', '1.json'), 'utf8')), { games: { 1: { summary: 'S', modes: ['Co-op'] }, 3: { timeToBeat: { normally: 5 } } } })
  assert.equal(readFileSync(join(root, 'info', '2.json'), 'utf8'), good)
  assert.deepEqual(timeProblems(root), [])
  assert.equal(dropFaultyTimes(root), 0)
  assert.equal(dropFaultyTimes(join(root, 'none')), 0, 'no info folder yet')
})

test('bug-300: a game with any time over 500 hours gives none', () => {
  const h = 3600
  assert.equal(timeToBeatOf({ hastily: 75 * h, normally: 16222 * h, completely: 216228 * h }), undefined, 'Content Warning')
  assert.equal(timeToBeatOf({ hastily: 60 * h, normally: 95 * h, completely: 1500 * h }), undefined, 'one is enough')
  assert.equal(timeToBeatOf({ normally: 500.1 * h }), undefined)
  assert.deepEqual(timeToBeatOf({ normally: 500 * h }), { normally: 500 }, '500 itself stays')
  const root = mkdtempSync(join(tmpdir(), 'info-'))
  mkdirSync(join(root, 'info'))
  writeFileSync(join(root, 'info', '1.json'), JSON.stringify({ games: { 1: { summary: 'S', timeToBeat: { normally: 847, completely: 1792 } }, 2: { timeToBeat: { normally: 500 } } } }))
  assert.deepEqual(timeProblems(root), ['info 1: times to beat are over 500 hours'])
  assert.equal(dropFaultyTimes(root), 1)
  assert.deepEqual(JSON.parse(readFileSync(join(root, 'info', '1.json'), 'utf8')), { games: { 1: { summary: 'S' }, 2: { timeToBeat: { normally: 500 } } } })
  assert.deepEqual(timeProblems(root), [])
})
