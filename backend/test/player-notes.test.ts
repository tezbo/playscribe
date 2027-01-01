// bug-313 (Jun's replay of 0.8.1): Assassin's Creed Valhalla 1.8.0 "Lists 20 new changes" counted a note, an instruction and weapon figures as new things.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { digestOf } from '../src/digest.ts'
import { isPlayerNote, isSizeLine, itemCategoryOf, tagNotes, withoutSizeLines } from '../src/ingest/notes.ts'
import { noteProblems } from '../src/quality.ts'
import type { NoteSection } from '../src/types.ts'

const section = (title: string, ...lines: string[]): NoteSection => ({ title, items: lines.map((text) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })) })

const NOTES = [
  'IMPORTANT NOTE: New Game+ will only appear as an option on the main menu after the player has saved a completed game after the 1.8.0 update, and after completing the "Holy Day" quest.',
  'For players that have already completed the "Holy Day" quest, you\'ll need to first load your completed save file, then save your game again and go to main menu.',
  '//Dev Note: Previously, teammates could use recovery items at extremely long distances.',
  'Developer’s Notes: The crash was related to specific files in the player’s save game.',
  'Please note that the release schedule may vary by platform.',
  '⚠️Important: this is not a replacement for the existing steering.',
  'Attention! The pack will be available until May 22 inclusive!',
  'If you encounter any issues, please let us know.',
  'Make sure to restart Steam and verify the integrity of the game files!',
  'Don’t forget to contact us with any bugs you might encounter!',
  'Please check in-game for detailed effects.',
]
const CHANGES = [
  '(Important!) When analyzing an item, the game would mistakenly show its description before analysis. Fixed.',
  'Important: Fixed a crash when loading a save',
  'Note: No longer increases lunge range.',
  'Note: Survivors no longer have a limited amount of Stalk points.',
  'Make sure that traps behave functionally the same at high framerates as they do at the default framerate',
  'Notes can now be pinned to the map',
  'Notebook: added a search box',
  'If you choose to skip the tutorial, the game no longer asks again later.',
  'If you encounter a Warden while crouched, it now loses track of you.',
  'Players should no longer encounter Glassbeard errors after switching Pirate Profiles.',
  'Please Hold mission: added a checkpoint',
  'Warning icons now show above exploding barrels',
]

test('bug-313: a note or an instruction is kept, typed as a note, and never counted, under any heading', () => {
  for (const t of NOTES) assert.ok(isPlayerNote(t), t)
  for (const heading of ['New Game+', 'Bug Fixes', 'Balance Changes', 'Changes']) {
    const notes = tagNotes([section(heading, 'Added a stable to the harbour for your horses', ...NOTES)])
    const items = notes.flatMap((s) => s.items)
    assert.equal(items.length, NOTES.length + 1, 'nothing is dropped')
    assert.ok(items.slice(1).every((i) => i.note === true && i.category === 'other'))
    const d = digestOf(notes)
    assert.equal(d.new + d.fixed + d.balance + d.other, 1, heading)
  }
})

test('bug-313: a line that says what changed is a change, however it opens', () => {
  for (const t of CHANGES) assert.equal(isPlayerNote(t), false, t)
  assert.ok(tagNotes([section('Changes', ...CHANGES)]).every((s) => s.items.every((i) => !i.note)))
})

test('bug-313: a change told after a label is a change, and a plain notice stays a note (Quinn on #1221)', () => {
  for (const t of [
    '(Important!) The Day 8 plague research storyline could reset on its own — fixed.',
    'Note: Multi-projectile weapons now only consume copper once.',
    'Please note: You can now Fast Travel to Fort Atlas for free.',
    '(Important!) Everyone’s skin should now look less plastic and be less shiny.',
    'Note: Weather settings are now saved after a game load and after closing the gameplay menu',
  ]) assert.equal(isPlayerNote(t), false, t)
  for (const t of ['Note: From now on, updates will continue weekly to ensure additions and bug fixes are correct.', 'Warning: Players now found editing their level will be banned.', 'Note: this update may take a while to download.'])
    assert.equal(isPlayerNote(t), true, t)
})

test('bug-313: a download size goes when the app shows it elsewhere, and is a note when nothing else holds it', () => {
  const sizes = section('Patch Sizes', 'Ubisoft Connect: 12.27 GB', 'Steam: 7.8 GB', 'Xbox Series X|S: 15.02 GB', 'PlayStation®5: 5.26 GB', 'PlayStation®4: 13.42 GB', 'Xbox One: 13.8 GB')
  const more = ['Patch Size: 12 MB', 'PS5 – 5 GB', 'Steam : About 6 GB (With High Resolution Texture Pack: About 16 GB total)', 'PlayStation 5: 22.9 GB (Version #: 01.014.000)', 'Download size: ~230MB']
  for (const t of [...sizes.items.map((i) => i.text), ...more]) assert.ok(isSizeLine(t), t)
  for (const t of ['Reduced build size on disk by 6.2 GB', 'Memory: 4 GB RAM', 'Xbox Series X|S: up to 100 GB', 'Optimized shaders, saving ~2GB of RAM usage', 'PC: lowered memory use by 2 GB', 'PC: 16 GB RAM']) assert.equal(isSizeLine(t), false, t)
  assert.deepEqual(withoutSizeLines(tagNotes([sizes]), true), [], 'the PS5 size is in Details')
  const kept = withoutSizeLines(tagNotes([sizes, section('Changes', 'Patch size: ~500MB', 'Fixed a crash')]), false)
  assert.deepEqual(kept.flatMap((s) => s.items.map((i) => [i.text, i.note ?? false])), [['PlayStation®5: 5.26 GB', true], ['Patch size: ~500MB', true], ['Fixed a crash', false]])
})

test('bug-313: a tuning figure is a balance change under a weapon heading or a new one, never under fixes', () => {
  for (const t of ['(With None) x1 → x1.16 base damage', 'Now has up to x0.6 animation speed when speed stat is 53.5 or lower', 'Now has x1 animation speed when speed stat is 76.4', 'Now grants +0.2 Evasion per level', 'No longer increases Stealth Damage', 'Cooldown 30 → 20 s', 'Base HP has been increased 170 ➜ 180.']) {
    assert.equal(itemCategoryOf(t, 'other'), 'balance', t)
    assert.equal(itemCategoryOf(t, 'new'), 'balance', t)
    assert.equal(itemCategoryOf(t, 'fixed'), 'fixed', t)
  }
  for (const t of ['Updated the engine 5.3 → 5.4', 'Now has 2 new endings', 'Increased frame rate 30 → 60', 'Fixed an issue showing damage 10 → 12 in the menu']) assert.notEqual(itemCategoryOf(t, 'other'), 'balance', t)
})

test('bug-313: the feed check fails on a counted note, a counted size and a digest that does not match its lines', () => {
  const ok = tagNotes([section('New', 'Added a mode', NOTES[0]!)])
  const release = (notes: NoteSection[], digest = digestOf(notes)) => [{ releases: [{ id: 'g@1', digest: digest as unknown as Record<string, unknown>, notes }] }]
  assert.deepEqual(noteProblems(release(ok)), [])
  const counted = [{ title: 'New', items: [{ text: NOTES[0]!, ps5ProOnly: false, pcOnly: false, category: 'new' as const }] }]
  assert.equal(noteProblems(release(counted)).length, 1)
  assert.equal(noteProblems(release([section('Patch Sizes', 'PS5: 5 GB')])).length, 1)
  assert.equal(noteProblems(release(ok, { new: 2, fixed: 0, balance: 0, other: 0, ps5: 0 })).length, 1)
})
