import assert from 'node:assert/strict'
import { test } from 'node:test'
import { extractNotes, flagWarned, isWarningLine, spoilerReach, tagNotes } from '../src/ingest/notes.ts'
import { quotedLinesOf } from '../src/digest.ts'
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

/** What a player sees: each group's title, and its hidden lines. */
const shown = (sections: NoteSection[]) => tagNotes(sections).map((s) => [s.title, s.items.filter((i) => i.spoiler).map((i) => i.text), s.items.filter((i) => !i.spoiler).map((i) => i.text)])

test('bug-331: a group warning hides nothing in another group, a sub-heading stored as a plain line included', () => {
  const out = shown([sec('Changes', 'Quests (beware of spoilers)', 'Fixed an issue where Ambrus did not appear at the mill.', 'Fixed an issue where The Hunt did not start.', 'Balance', 'Reduced the stamina cost of dodging.', 'Increased the damage of axes.')])
  assert.deepEqual(out.find(([t]) => t === 'Balance')?.[1], [])
  assert.equal(out.flatMap((s) => s[1]).length, 2)
})

test('bug-331: "(Spoiler)" alone covers the names under it, not the plain changes after them (Crimson Desert)', () => {
  assert.deepEqual(hidden([sec('Content', 'Bosses can be fought again.', '(Spoiler)', 'Kearush the Slayer', 'Goyen', 'Reduced the materials needed to craft wagons.', 'Improved the map.'), sec('Others', 'Players can no longer open the menu while falling.')]), ['Kearush the Slayer', 'Goyen'])
})

test('bug-331: a save fault always shows, and a spoiler list above it stays hidden (Blue Prince 1.4.5)', () => {
  const out = flagWarned([
    sec('Patch 1.4.5 Changelog', 'Fixed the rollback bug that was interfering with saving the game on PlayStation for some users', 'LATE GAME SPOILERS BELOW', 'The Blue Door now opens.'),
    sec('PlayStation 5 Save Rollback Issue', 'This issue was caused by a duplication of data on the console.'),
    sec('LATE GAME SPOILER CHANGELOG BELOW', 'Lever pull cinematics can now be skipped.'),
    sec('EVEN DEEPER', 'Cleaned up the symbols of Question 33.'),
  ])
  assert.deepEqual(out.map((s) => s.items.filter((i) => i.spoiler).length), [1, 0, 1, 1])
  // A save line that names a place is still a spoiler.
  assert.deepEqual(hidden([sec('SPOILERS', 'Fixed a corrupted save after the Ending of The Hunt.')]).length, 1)
})

test('bug-331: "END SPOILERS" ends the warning and is not one', () => {
  assert.equal(spoilerReach('END SPOILERS', true), null)
  assert.deepEqual(hidden([sec('Story', 'SPOILERS AHEAD', 'The Hunt now starts.', 'END OF SPOILERS', 'The Mill can be entered.'), sec('General', 'The Map can be zoomed.')]), ['The Hunt now starts.'])
})

test('bug-331: no warning is a change or quoted as one, hedged or not', () => {
  for (const t of ['Please be aware of the plot spoilers below!', 'Warning; This post and vlog contain SPOILERS for new content!', 'You can check out the full patch notes below (minor spoiler alert), and keep your eyes peeled for a video', 'Read on for loot spoilers!', 'Now is the time to reveal more details about this new content. Watch out for spoilers', 'SPOILER WARNING - some of the descriptions below may contain spoilers.']) {
    assert.ok(isWarningLine(t), t)
    const notes = tagNotes([sec('Changes', t, 'Added a new weapon.')])
    assert.equal(notes[0]!.items[0]!.note, true, t)
    assert.ok(!(quotedLinesOf(notes).keyChanges ?? []).some((k) => /spoiler/i.test(k)), t)
  }
  for (const t of ['Fixed unintentional spoiler in mask inventory item description', 'Added new customization options: Bullbars, Lightbars, Rims, Spoilers, and Stickers', 'The Rock in the backyard can now be broken (No Spoilers)', "The epilogue now handles Renata's career correctly. The section below contains spoilers."]) assert.equal(isWarningLine(t), false, t)
})

test('bug-333: a list the page folded away "to prevent spoilers" is hidden, and the changes after it show (Crimson Desert)', () => {
  const fold = '(To prevent spoilers, details are listed in the dropdown menu below.)'
  assert.deepEqual(hidden([sec('Changes', `Added more bosses. ${fold}`, '[expand type=details]', 'Corrupted Caliburn', 'Goyen: Spire of the Sun', 'Summoned pets will now rest together with the character when resting in a bed.', 'Added the Sigil of Pywel.')]), ['Corrupted Caliburn', 'Goyen: Spire of the Sun'])
  assert.deepEqual(hidden([sec('Others', `Applied bug fixes regarding specific bosses. ${fold}`, '[expand type=details]', 'Fixed an issue where Titan would stop moving.', 'Fixed an issue where the player would respawn at unnatural locations.', 'Fixed an issue with the Kuku Gardening Pack.')]), ['Fixed an issue where Titan would stop moving.'])
  assert.deepEqual(hidden([sec('Content', 'Added 5 new mounts.', '(To prevent spoilers, mounts are listed in the dropdown menu below.)'), sec('Mounts', 'Legendary Animals: White Bear, Silver Fang', 'Added the "Refinement Token" item.'), sec('Controls', 'Kliff runs faster.')]), ['Legendary Animals: White Bear, Silver Fang'])
  assert.ok(isWarningLine('(To prevent spoilers, mounts are listed in the dropdown menu below.)'))
})

test('bug-333: a warning title with "some spoilers included" hides its notes, and jokes hide nothing', () => {
  assert.equal(spoilerReach('WARNING: SOME SPOILERS INCLUDED IN THE PATCH NOTES', true), 'post')
  assert.equal(spoilerReach('Here they are. Contained in here are some spoilers for various story points'), 'post')
  for (const t of ['Can there be a more romantic car? (Spoilers: Yes, but it sure is pretty)', 'An improvement patch is coming (spoiler: optimization and major fixes are included)', 'Small spoiler: You can also complete challenges by playing War Tales.']) assert.equal(spoilerReach(t), null, t)
  assert.equal(spoilerReach('(SPOILER) The white page no longer appears from a marker switch.'), 'line')
})

test('bug-333: a look ahead at new content hides its story lines only (Ravenswatch, Kintarō)', () => {
  assert.deepEqual(hidden([sec('Changes', 'Now is the time to reveal more details about this new content. Watch out for spoilers!', 'The DLC will be released on October 12.'), sec('DLC', "Discover Kintarō's story in his fully voiced storyline.", 'It costs $7.99.')]), ["Discover Kintarō's story in his fully voiced storyline."])
})
