import assert from 'node:assert/strict'
import { test } from 'node:test'
import { basicsOf, timeToBeatOf } from '../src/igdbBasics.ts'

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
