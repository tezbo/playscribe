import { test } from 'node:test'
import assert from 'node:assert/strict'
import { itemCategoryOf } from '../src/ingest/notes.ts'

const of = (t: string, section: 'other' | 'balance' | 'fixed' | 'new' = 'other') => itemCategoryOf(t, section)

test('mf-04: a fix reads as a fix behind a number, a bullet mark, a spoiler tag or a label', () => {
  for (const t of ['2. Fixed some text description errors.', '・ Fixed an issue occurring after buying back', '(Spoiler) Fixed an issue with the coil', 'Winchester M1866 - fixed the hammer staying uncocked', 'Minor bug fixes.', 'Fixing issue where thieves bumped', 'An issue with displaying story elements has been fixed.', 'Skins disappearing - Fixed'])
    assert.equal(of(t), 'fixed', t)
})

test('mf-04: "no longer" counts as a fix only beside a fault word', () => {
  assert.equal(of('Perishable items left on the ground will no longer disappear over time.'), 'fixed')
  assert.equal(of('Having a joystick connected no longer leads to a crash on startup'), 'fixed')
  assert.equal(of('Chests no longer drop gold'), 'other')
})

test('mf-04: prose that only mentions fixes is not a fix line', () => {
  for (const t of ['Today we have a small update targeting key fixes', 'We have a lot of great fixes for you today. Here is the list:', 'Fixed price of items', 'Hey folks! Fixes below'])
    assert.notEqual(of(t), 'fixed', t)
})

test('mf-04: a volume, menu or camera change is never balance, under any heading', () => {
  assert.equal(of('Adjusted sound volumes throughout the game.'), 'other')
  assert.equal(of('Reduced the volume of the ambient sound', 'balance'), 'other')
  assert.equal(of('Adjusted camera behavior.', 'balance'), 'other')
  assert.equal(of('Increased damage of the sword'), 'balance')
  assert.equal(of('Reduced boss health', 'balance'), 'balance')
  assert.equal(of('Increased the volume of the gunshots, damage unchanged', 'balance'), 'balance')
})

test('mf-04: a fix heading still decides for its lines', () => {
  assert.equal(of('Adjusted the camera', 'fixed'), 'fixed')
})
