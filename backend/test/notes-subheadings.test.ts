import { test } from 'node:test'
import assert from 'node:assert/strict'
import { extractNotes } from '../src/ingest/notes.ts'
import { digestOf, headlinesOf } from '../src/digest.ts'
import { alertCopy, updateNameOf } from '../src/push/notify.ts'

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

test('headline, key changes and alert body are real changes, not headings or lead-ins', () => {
  const n = extractNotes(POST)
  const h = headlinesOf(n, '')
  assert.ok(![h.headline, ...(h.keyChanges ?? [])].some((t) => /Nik Skandaro|includes|Improvements and Fixes/.test(t ?? '')))
  const body = alertCopy('Star Wars: Galactic Racer', 'STAR WARS: Galactic Racer™ - Speed Legends Update', digestOf(n), true, h.headline).body
  assert.match(body, /^Speed Legends Update: /)
  assert.ok(body.length <= 110)
})

test('the update name drops the game name; other titles stay whole', () => {
  assert.equal(updateNameOf('STAR WARS: Galactic Racer™ - Speed Legends Update', 'Star Wars: Galactic Racer'), 'Speed Legends Update')
  assert.equal(updateNameOf('Update 1.1', 'Dawnwalker'), 'Update 1.1')
  assert.equal(updateNameOf('Dawnwalker', 'Dawnwalker'), 'Dawnwalker')
  assert.equal(updateNameOf('Dawnwalker: Update 2', 'Dawnwalker'), 'Update 2')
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
