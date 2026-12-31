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

test('bug-298: a line that opens with a plain fix word is a fix under any heading', () => {
  // Vampire Survivors 1.15, under "For the list of new content, please see here".
  for (const t of ['Fixed uppercut a Red Reaper secret doesn\'t function in online', '- Fix an issue with loading the latest save', 'Bugfix: projectiles should now despawn correctly', 'Bug fix for game hanging', '[PS5] Fixed a crash', 'Resolved an issue where the timer stopped', 'Corrected some text.', 'Fixes a bug where a card stayed locked'])
    for (const heading of ['new', 'balance'] as const) assert.equal(of(t, heading), 'fixed', `${heading}: ${t}`)
})

test('bug-298: any other line keeps its heading\'s kind', () => {
  for (const t of [
    'Added a fixed camera', 'Improved startup speed when having many DLCs', 'Stopped errors from occurring when closing merchant pages', 'Prevents rulers from starting with ascension traits', 'Prevented hiring during battle', 'Addressed lighting issues.',
    'Bug Fixes and Balance Adjustments', 'Fixes/Other', 'Fixed-rate loans', 'Fixed 60 fps mode', 'Fixed camera mode', 'Fixed Assets: Your Black Site will now count as fixed assets', 'Fixed Range Increase', 'Fixed Seed Mode', 'Fixed damage 10 to 14', 'Fixer outfit', 'New armour. Fixed a crash too',
  ]) for (const heading of ['new', 'balance'] as const) assert.equal(of(t, heading), heading, `${heading}: ${t}`)
})
