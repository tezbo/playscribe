import assert from 'node:assert/strict'
import { test } from 'node:test'
import { extractNotes, flagWarned, spoilerReach } from '../src/ingest/notes.ts'
import type { NoteSection } from '../src/types.ts'

// bug-331 (R-5): a studio's own spoiler warning hides the lines it covers, whatever words it uses.
const sec = (title: string, ...texts: string[]): NoteSection => ({ title, items: texts.map((text) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })) })
const hidden = (sections: NoteSection[]) => flagWarned(sections).flatMap((s) => s.items.filter((i) => i.spoiler).map((i) => i.text))

test('bug-331: what each warning covers', () => {
  for (const t of ['Please be aware of the plot spoilers below!', 'Watch out for story spoilers below!', 'Spoilers Ahead!', 'LATE GAME SPOILERS BELOW', '[SPOILERS BELOW]', 'The changelog below contains spoilers.',
    'Please note: the detailed patch notes contain story spoilers.', 'Be forewarned, this changelog does contain minor spoilers:', 'The patch notes do contain some spoilers, so be warned!', 'So! What’s in the 1.3 update, you might ask? Spoilers beware!',
    'Without waiting, here are the patch notes for Symphonia 1.1.0 (spoilers ahead !) :', 'Fixed issues related to the mouse cursor.: Warning! The following bug fixes contain spoilers for the game:', 'Spoiler Warning: These notes cover a lot of new content in the second part of the story.', 'Spoiler Alert: If you haven’t completed Mouthwashing, stop here.']) assert.equal(spoilerReach(t), 'post', t)
  for (const t of ['SPOILERS', '(Spoiler)', 'SPOILER FIXES', 'Fixed Bugs (SPOILERS)', 'The following two fixes contain major spoilers for the story of Sunderfolk.', 'The section below contains spoilers.', 'Boss spoiler: Town of Saints',
    "Caution. Spoilers ahead for the main story of Assassin's Creed Mirage."]) assert.equal(spoilerReach(t), 'group', t)
  for (const t of ["(Spoiler) Hurley now properly runs from Vaillancourt.", 'SPOILER: Priss no longer kidnaps the player if they talk to Scott.', "Can no longer whip Cone Hulk when it's hidden (spoilers!!)",
    '(This section contains story spoilers! Read at your own risk) Fixed an issue where the Rabbits leave.', 'Eggs hatch after some time. Spoiler alert: you don’t want the eggs to hatch.']) assert.equal(spoilerReach(t), 'line', t)
  for (const t of ['!!!SPOILERS!!!', 'MAIN & SIDE QUESTS (beware of spoilers)', 'Boss Bug Fixes (spoilers)', 'The Following Section May Contain Spoilers']) assert.equal(spoilerReach(t, true), 'group', t)
  for (const t of ['MAJOR SPOILERS AHEAD!', 'Patch Notes (Beware Spoilers!)', 'The following patch notes contains spoilers']) assert.equal(spoilerReach(t, true), 'post', t)
})

test('bug-331: hedged lines, car parts, videos and pages elsewhere flag nothing', () => {
  for (const t of ['SPOILER WARNING - Please keep in mind that some of the descriptions below may contain spoilers. Proceed at your own risk!', 'Fixed rear spoiler clipping on the GT.', 'Customization Options: Lightbars, Spoilers, Rims, Bullbars, and Stickers',
    'Fixed car visuals not resetting correctly when restarting the race (for example the spoiler would stay open).', 'The official walkthrough video is now available. It contains many spoilers!', "Spoiler warning added to the Digital Deluxe Edition's Art book menu",
    'Full patch notes (with spoilers) can be found here and here', 'FIVE new achievements added (no spoilers)', 'Hiding patch notes to avoid spoilers.', 'These mostly include hoods, grilles, spoilers, fender flares and similar parts.', "Fixed the Spoiler Log's location of random items", 'Ripper Shotgun: [Name contains spoilers]', 'WARNING: SOME SPOILERS INCLUDED AT THE BOTTOM OF THE PATCH NOTES:']) assert.equal(spoilerReach(t), null, t)
  assert.equal(spoilerReach('Spoiler-free highlights', true), null)
  assert.equal(spoilerReach('Spoiler-less markings', true), null)
  assert.equal(spoilerReach('List of changes (may contain spoilers)', true), null)
})

test('bug-331: an intro warning covers every later group; a warning heading only its own; technical lines still show', () => {
  assert.deepEqual(hidden([sec('Highlights', 'Fixed a crash.', 'Please be aware of the plot spoilers below!'), sec('Quests', 'The Hunt now starts.'), sec('Areas', 'The bridge can be crossed.', 'Improved performance.')]), ['The Hunt now starts.', 'The bridge can be crossed.'])
  assert.deepEqual(hidden([sec('SPOILERS', 'The last boss can be parried.'), sec('General', 'The map can be zoomed.')]), ['The last boss can be parried.'])
})

test('bug-331: Dawnwalker 1.1: a box label run into its first line goes, and the group is hidden', () => {
  const out = flagWarned([sec('Quests', 'Spoiler: click to reveal quest fixes Fixed an issue that caused Coen to deal less damage.', 'Ambrus now waits at the mill.'), sec('Art', 'The sky is clearer.')])
  assert.deepEqual(out[0]!.items.map((i) => [i.text, i.spoiler]), [['Fixed an issue that caused Coen to deal less damage.', true], ['Ambrus now waits at the mill.', true]])
  assert.equal(out[1]!.items[0]!.spoiler, undefined)
})

test('bug-331: a warning heading with nothing under it covers what follows when a post is read', () => {
  const notes = extractNotes('[h2]General[/h2][list][*]The map can be zoomed.[/list][h2]SPOILERS[/h2][h3]Quests[/h3][list][*]The Hunt now starts.[/list]')
  assert.deepEqual(notes.flatMap((s) => s.items).map((i) => !!i.spoiler), [false, true])
})
