import { test } from 'node:test'
import assert from 'node:assert/strict'
import { extractNotes } from '../src/ingest/notes.ts'
import { quotedLinesOf as headlinesOf } from '../src/digest.ts'
import { alertCopy } from '../src/push/notify.ts'

// Terry 7 Dec 2026, STAR WARS: Galactic Racer "Speed Legends Update": bold-only lines were bullets inside the group above.
const POST = `[b]Multiplayer Balance - Fola Kanjen:[/b]
[list]
[*]The Bounce Back trait now permanently increases Speed rather than granting Surging.
[/list]
[b]Multiplayer Balance – Nik Skandaro [/b]
[list]
[*]Power to Thrusters trait lasts for 15s (previously 10s).
[/list]
In terms of other improvements and bug fixes, this update includes:

[b]Multiplayer Improvements and Fixes[/b]
[list]
[*]Fixed an issue where a player could lose credits in Multiplayer.
[/list]`

test('a bold-only line is a sub-heading, and a lead-in line is not a change', () => {
  const n = extractNotes(POST)
  assert.deepEqual(n.map((s) => [s.title, s.items.length]), [['Multiplayer Balance - Fola Kanjen', 1], ['Multiplayer Balance – Nik Skandaro', 1], ['Multiplayer Improvements and Fixes', 1]])
  assert.ok(!n.flatMap((s) => s.items).some((i) => /other improvements|Nik Skandaro/.test(i.text)))
})

test('a bold lead-in to a sentence on the same line stays text', () => {
  const n = extractNotes('[b]Fixed:[/b] the menu crash on start.\n[b]Note[/b] this is a longer sentence about things.')
  assert.equal(n.length, 1)
  assert.equal(n[0]!.items.length, 2)
})

test('headline and key changes are real changes, not headings or lead-ins; the alert quotes nothing', () => {
  const n = extractNotes(POST)
  const h = headlinesOf(n, '')
  assert.ok(![h.headline, ...(h.keyChanges ?? [])].some((t) => /Nik Skandaro|includes|Improvements and Fixes/.test(t ?? '')))
  assert.equal(alertCopy('Star Wars: Galactic Racer').body, 'Star Wars: Galactic Racer has a new PS5 update.')
})

test('spoilers: a [spoiler] span and lines after a spoiler warning are flagged, and never lead an alert', () => {
  const n = extractNotes('[h2]Story[/h2]\n[list]\n[*]Added a long fight with the secret boss Vorrak at the end.\n[/list]\n[spoiler][list][*]Vorrak now drops the Crown of Ash when defeated.[/list][/spoiler]\n[list][*]Fixed a crash when opening the map screen.[/list]')
  const items = n.flatMap((s) => s.items)
  assert.equal(items.find((i) => /Crown/.test(i.text))?.spoiler, true)
  assert.equal(items.find((i) => /crash/.test(i.text))?.spoiler, undefined)
  const w = extractNotes('Be advised, the following notes contain spoilers.\n- Vorrak was moved to the final act of the game story.\n- Another story change that follows.')
  assert.deepEqual(w.flatMap((s) => s.items.map((i) => i.spoiler === true)), [false, true, true])
  assert.ok(!(headlinesOf(w).headline ?? '').includes('Vorrak'))
})

test('negative cases: Windows paths and emoji stay as they were', () => {
  const n = extractNotes('- Moved saves to C:\\Users\\Name\\Saves folder.\n- Fixed save handling in mods.\n- 👨‍👩‍👧 Family badge added.')
  assert.deepEqual(n[0]!.items.map((i) => i.text), ['Moved saves to C:\\Users\\Name\\Saves folder.', 'Fixed save handling in mods.', '👨‍👩‍👧 Family badge added.'])
})

test('a re-read that only regroups replaces the stored notes; one that drops words does not', async () => {
  const { onlyRegroups } = await import('../src/store.ts')
  const item = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const old = [{ title: 'Balance', items: [item('Fix A.'), item('Multiplayer Fixes'), item('Fix B.'), item('In terms of other fixes, this update includes:')] }]
  assert.equal(onlyRegroups(old, [{ title: 'Balance', items: [item('Fix A.')] }, { title: 'Multiplayer Fixes', items: [item('Fix B.')] }]), true)
  assert.equal(onlyRegroups(old, [{ title: 'Balance', items: [item('Fix A.')] }, { title: 'Multiplayer Fixes', items: [] }]), false)
})

// Priya's feed-wide diff (7 Dec 2026): Hades II had 397 items become 512 because an inline [spoiler] span split its line.
test('an inline [spoiler] span flags its whole line and never splits it', () => {
  const post = '[list]\n[*]Fixed the boss [spoiler]Typhon[/spoiler] not appearing after the third phase.\n[*]Added a new weapon aspect, [spoiler]Aspect of Zagreus[/spoiler], to the arsenal.\n[*]Fixed a crash on the map screen.\n[/list]'
  const items = extractNotes(post).flatMap((s) => s.items)
  assert.equal(items.length, 3)
  assert.equal(items[0]!.text, 'Fixed the boss Typhon not appearing after the third phase.')
  assert.deepEqual(items.map((i) => i.spoiler === true), [true, true, false])
  assert.equal(items[1]!.text, 'Added a new weapon aspect, Aspect of Zagreus, to the arsenal.')
})

test('a re-read that only adds spoiler flags replaces the stored notes; one that changes a word does not', async () => {
  const { onlyAddsSpoilerFlags } = await import('../src/store.ts')
  const item = (text: string, spoiler?: boolean) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const, ...(spoiler ? { spoiler } : {}) })
  const old = [{ title: 'Fixes', items: [item('Fixed the boss Typhon.'), item('Fixed a crash.')] }]
  assert.equal(onlyAddsSpoilerFlags(old, [{ title: 'Fixes', items: [item('Fixed the boss Typhon.', true), item('Fixed a crash.')] }]), true)
  assert.equal(onlyAddsSpoilerFlags(old, [{ title: 'Fixes', items: [item('Fixed the boss Typhon!', true), item('Fixed a crash.')] }]), false)
  assert.equal(onlyAddsSpoilerFlags(old, old), false)
})

test('a hedged spoiler warning flags nothing; a definite one flags the lines after it (AC Shadows 1.0.2)', () => {
  const hedged = extractNotes('[h2]LIST OF BUG FIXES[/h2]\nSPOILER WARNING - Please keep in mind that some of the descriptions below may contain spoilers. Proceed at your own risk!\n- Fixed a crash in the opening mission.\n- Fixed a stuck door in the castle.')
  assert.equal(hedged.flatMap((s) => s.items).filter((i) => i.spoiler).length, 0)
  const definite = extractNotes('[h2]Fixes[/h2]\nBe advised, the following notes contain spoilers.\n- Fixed the door staying shut after the lab sequence.')
  assert.equal(definite.flatMap((s) => s.items).filter((i) => i.spoiler).length, 1)
})

test('credit and spec lines never lead a release (Priya, 7 Dec 2026: Ys IX, Trails, Primal Planet)', () => {
  const it = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const n = [{ title: 'Changes', items: [it('Translator: Du Zhao, GAME KING'), it('Graphics: Intel HD Graphics 620 (Integrated)'), it('Tested on Ubuntu 16.04: 1.b) Mac OS X'), it('Fixed a crash when loading a save file.')] }]
  assert.equal(headlinesOf(n, '').headline, 'Fixed a crash when loading a save file')
})

test('a real line that begins "Available" or "Version" is not taken for a sub-heading (Launch rows)', () => {
  const it = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  assert.equal(headlinesOf([{ title: 'Launch', items: [it('Available on PC, PlayStation 5 and Xbox Series X|S')] }], '').headline, 'Available on PC, PlayStation 5 and Xbox Series X|S')
  // and a capitalised sub-heading still is one
  assert.equal(headlinesOf([{ title: 'Changes', items: [it('Multiplayer Balance – Nik Skandaro')] }], '').headline, undefined)
})

// mf-regroup: source headings are groups, never changes (Blood of Dawnwalker 1.2.1: "7 changes" for 3).
import { regroupBareHeadings, tagNotes as tagNotesForRegroup } from '../src/ingest/notes.ts'

test('a bold paragraph wrapped in [p] is a heading, and the closing promise and thank-you is no change', async () => {
  const { extractNotes } = await import('../src/ingest/notes.ts')
  const body = '[h3][b]Change list:[/b][/h3][p][b]General[/b][/p][list][*][p]Multiple fixes and improvements to the Simplified Chinese localization.[/p][/*][/list][p][b]Stability[/b][/p][list][*][p]Multiple optimization changes to reduce Out of Memory crashes across all platforms.[/p][/*][/list][p][b]Miscellaneous[/b][/p][list][*][p]Readables available via the Eclipse Edition can now be downloaded.[/p][/*][/list][h3]We will continue to make improvements so that you can enjoy [b]The Blood of Dawnwalker[/b] more comfortably. [b]Thank you for your support and patience.[/b][/h3]'
  const notes = tagNotesForRegroup(extractNotes(body), true)
  assert.deepEqual(notes.map((s) => s.title), ['General', 'Stability', 'Miscellaneous'])
  assert.equal(notes.reduce((n, s) => n + s.items.length, 0), 3)
  assert.equal(notes[0]!.items[0]!.category, 'fixed')
})

test('notes stored with their headings as items are regrouped on read: labels from the list only, an empty label goes, table cells stay', () => {
  const it = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const stored = [{ title: 'Change list', items: ['Stability', 'Reduced memory crashes.', 'Misc', 'Price', '10', 'Gameplay'].map(it) }]
  const out = regroupBareHeadings(stored)
  assert.deepEqual(out.map((s) => [s.title, s.items.map((i) => i.text)]), [['Stability', ['Reduced memory crashes.']], ['Misc', ['Price', '10']]])
  assert.equal(regroupBareHeadings([{ title: 'Changes', items: ['Price', 'Base Stats'].map(it) }])[0]!.items.length, 2)
})

test('"New" alone is a table cell or a one-word change, never a heading (Trails in the Sky 1.07 terminology table)', () => {
  const it = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const out = regroupBareHeadings([{ title: 'Adjusted English Terminology', items: ['Old', 'New', 'Hollow', 'New'].map(it) }])
  assert.equal(out.length, 1)
  assert.equal(out[0]!.items.length, 4)
})

test('"Known Issues" is not a heading label: a section of that name would publish its lines as followed known issues (issues.ts)', () => {
  const it = (text: string) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })
  const out = regroupBareHeadings([{ title: 'Changes', items: ['Stability', 'Fixed a crash.', 'Known Issues', 'Rare freeze on load.'].map(it) }])
  assert.deepEqual(out.map((s) => s.title), ['Stability'])
  assert.equal(out[0]!.items.length, 3)
})

test('bug-263: a first line that only announces the update is not a change, a line with news stays', async () => {
  const { tagNotes, isAnnouncementLine } = await import('../src/ingest/notes.ts')
  const it = (text: string) => ({ text, category: 'other' as const, pcOnly: false, ps5ProOnly: false })
  assert.equal(isAnnouncementLine('Update 1.1 is out now on PC, PlayStation 5, and Xbox Series X|S!'), true)
  assert.equal(isAnnouncementLine('Patch 1.18 is now live, and the DLC final release date is now set for February 26th!'), false)
  assert.equal(isAnnouncementLine('A small hotfix is live on every platform fixing a bug from update 1.6.'), false)
  const out = tagNotes([{ title: 'Changes', items: [it('Update 1.1 is out now on PC, PlayStation 5, and Xbox Series X|S!')] }, { title: 'Miscellaneous', items: [it('Added controller deadzone settings in Options.')] }])
  assert.deepEqual(out.map((s) => s.title), ['Miscellaneous'])
  const alone = tagNotes([{ title: 'Changes', items: [it('Patch 1.0.4 is now live!')] }])
  assert.equal(alone[0]?.items.length, 1)
})

test('bug-263: "Highlights" is a heading only alone between two long lines', async () => {
  const { regroupBareHeadings } = await import('../src/ingest/notes.ts')
  const it = (text: string) => ({ text, category: 'other' as const, pcOnly: false, ps5ProOnly: false })
  const long = (n: number) => `Added a long enough line number ${n} of this group.`
  const mid = regroupBareHeadings([{ title: 'New Features', items: [it(long(1)), it('Highlights'), it(long(2))] }])
  assert.deepEqual(mid.map((s) => s.title), ['New Features', 'Highlights'])
  const cell = regroupBareHeadings([{ title: 'Changes', items: [it('Highlights'), it(long(1))] }])
  assert.deepEqual(cell.map((s) => s.title), ['Changes'])
  const short = regroupBareHeadings([{ title: 'Changes', items: [it(long(1)), it('Overview'), it('Price')] }])
  assert.deepEqual(short.map((s) => s.title), ['Changes'])
})

test('bug-266: a first line that names what the update fixes is a change, not only an announcement', async () => {
  const { tagNotes, isAnnouncementLine } = await import('../src/ingest/notes.ts')
  const it = (text: string) => ({ text, category: 'other' as const, pcOnly: false, ps5ProOnly: false })
  const lead = 'Patch 1.4.1 (Hotfix) is now live, which addresses an issue that was causing servers to crash.'
  assert.equal(isAnnouncementLine(lead), false)
  assert.equal(isAnnouncementLine('Title Update #15.1 is now available and addresses instances of a stability issue that could have occurred.'), false)
  assert.equal(isAnnouncementLine('Hotfix 1.30.1 has been released to address an issue impacting the sprint bar'), false)
  const out = tagNotes([{ title: 'Changes', items: [it(lead), it('Please restart your game to update to 1.4.1!')] }])
  assert.equal(out[0]?.items[0]?.text, lead)
})

test('bug-266: a first line that says PC only, a test build or other platforms later stays; one naming PS5 or every platform goes', async () => {
  const { isAnnouncementLine } = await import('../src/ingest/notes.ts')
  for (const kept of [
    'Patch 1.10 for DEATH STRANDING 2: ON THE BEACH is out now on PC!',
    'Hotfix #49 (1.5.2) is now live on Steam and it will shortly be live on our other platforms.',
    'Update 2.5 of the Early Access of The Bus is now available as BETA for testing.',
    'Patch 0.2.6.1649 is now available on the Public Beta Branch.',
    "DIRT 5's Energy Content Pack and FREE Update 3.00 are rolling out now for all platforms!",
    'Update 1.4 is now available on Xbox Series X|S!',
    'Patch 1.4 is out now on Nintendo Switch!',
    'The notes for Patch 5.21 are now available and include details on the updates to the Ishgardian',
    'Update 2.2.0 is now available to download from January 28, 2025.',
    'Patch 1 is live July 31st at 1am BST!',
  ]) assert.equal(isAnnouncementLine(kept), false, kept)
  for (const dropped of [
    'Update 1.1 is out now on PC, PlayStation 5, and Xbox Series X|S!',
    'Update 1.9.0 for CarX Street is now available on Steam, Xbox, and PlayStation.',
    'Hotfix 11 is now available on PC and consoles.',
    'Hotfix 2.0.2 is now live on all platforms!',
    'EA SPORTS FC 27 version 1.2.1 is now live and includes the updates below.',
  ]) assert.equal(isAnnouncementLine(dropped), true, dropped)
})
